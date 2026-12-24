# GPL-3.0-only, with an additional permission: LICENSE-SCOPE.md
"""Launch the calling game as a photograph worker on a separate Windows desktop."""
from contextlib import ExitStack
import ctypes as ct
from ctypes import wintypes as wt
import os
from pathlib import Path
import subprocess
import sys
import uuid

import _winapi
import msvcrt
from studio_shaders import claim_renderer_home, install_for_worker, prepare_lazy_scene


class BasicLimits(ct.Structure):
    _fields_ = [("process_time", ct.c_int64), ("job_time", ct.c_int64), ("flags", wt.DWORD),
                ("min_working_set", ct.c_size_t), ("max_working_set", ct.c_size_t),
                ("processes", wt.DWORD), ("affinity", ct.c_size_t), ("priority", wt.DWORD),
                ("scheduling", wt.DWORD)]


class ExtendedLimits(ct.Structure):
    _fields_ = [("basic", BasicLimits), ("io_counters", ct.c_uint64 * 6),
                ("memory_limits_and_peaks", ct.c_size_t * 4)]


class StartupInfo(ct.Structure):
    _fields_ = [("size", wt.DWORD), ("reserved", wt.LPWSTR), ("desktop", wt.LPWSTR), ("title", wt.LPWSTR),
                ("window_position_and_style", wt.DWORD * 7), ("flags", wt.DWORD),
                ("show", wt.WORD), ("reserved_size", wt.WORD), ("reserved_data", ct.c_void_p),
                ("stdin", wt.HANDLE), ("stdout", wt.HANDLE), ("stderr", wt.HANDLE),
                ("attributes", ct.c_void_p)]


class ProcessInfo(ct.Structure):
    _fields_ = [("process", wt.HANDLE), ("thread", wt.HANDLE), ("pid", wt.DWORD), ("tid", wt.DWORD)]


def bind(library, name, result, *arguments):
    call = getattr(library, name)
    call.restype = result
    call.argtypes = arguments
    return call


def checked(value):
    if not value:
        raise ct.WinError(ct.get_last_error())
    return value


def run_on_studio_desktop(executable, args, parent_handle, env):
    kernel = ct.WinDLL("kernel32", use_last_error=True)
    user = ct.WinDLL("user32", use_last_error=True)
    station_handle = bind(user, "GetProcessWindowStation", wt.HANDLE)
    create_desktop = bind(user, "CreateDesktopW", wt.HANDLE, wt.LPCWSTR, ct.c_void_p,
                          ct.c_void_p, wt.DWORD, wt.DWORD, ct.c_void_p)
    close_desktop = bind(user, "CloseDesktop", wt.BOOL, wt.HANDLE)
    object_info = bind(user, "GetUserObjectInformationW", wt.BOOL, wt.HANDLE, ct.c_int, ct.c_void_p,
                       wt.DWORD, ct.POINTER(wt.DWORD))
    create_job = bind(kernel, "CreateJobObjectW", wt.HANDLE, ct.c_void_p, wt.LPCWSTR)
    set_limits = bind(kernel, "SetInformationJobObject", wt.BOOL, wt.HANDLE, ct.c_int, ct.c_void_p, wt.DWORD)
    init_attributes = bind(kernel, "InitializeProcThreadAttributeList", wt.BOOL, ct.c_void_p,
                           wt.DWORD, wt.DWORD, ct.POINTER(ct.c_size_t))
    update_attribute = bind(kernel, "UpdateProcThreadAttribute", wt.BOOL, ct.c_void_p, wt.DWORD,
                            ct.c_size_t, ct.c_void_p, ct.c_size_t, ct.c_void_p, ct.c_void_p)
    free_attributes = bind(kernel, "DeleteProcThreadAttributeList", None, ct.c_void_p)
    create_process = bind(kernel, "CreateProcessW", wt.BOOL, wt.LPCWSTR, wt.LPWSTR, ct.c_void_p,
                          ct.c_void_p, wt.BOOL, wt.DWORD, ct.c_void_p, wt.LPCWSTR,
                          ct.POINTER(StartupInfo), ct.POINTER(ProcessInfo))

    with ExitStack() as cleanup:
        job = checked(create_job(None, None))
        cleanup.callback(_winapi.CloseHandle, job)
        limits = ExtendedLimits()
        limits.basic.flags = 0x2000  # JOB_OBJECT_LIMIT_KILL_ON_JOB_CLOSE
        checked(set_limits(job, 9, ct.byref(limits), ct.sizeof(limits)))

        station = checked(station_handle())
        station_name = ct.create_unicode_buffer(260)
        needed = wt.DWORD()
        checked(object_info(station, 2, station_name, ct.sizeof(station_name), ct.byref(needed)))
        name = "TriggerOnStudio_" + uuid.uuid4().hex
        desktop = checked(create_desktop(name, None, None, 0, 0x00C7, None))
        cleanup.callback(close_desktop, desktop)
        streams = [msvcrt.get_osfhandle(stream.fileno()) for stream in (sys.stdin, sys.stdout, sys.stderr)]
        handles = list(dict.fromkeys(streams))
        for handle in handles:
            inherited = os.get_handle_inheritable(handle)
            os.set_handle_inheritable(handle, True)
            cleanup.callback(os.set_handle_inheritable, handle, inherited)
        # Python's STARTUPINFO omits lpDesktop. Specify it explicitly and
        # restrict inherited handles to the three pipes with STARTUPINFOEX.
        length = ct.c_size_t()
        init_attributes(None, 2, 0, ct.byref(length))
        attributes = ct.create_string_buffer(length.value)
        checked(init_attributes(attributes, 2, 0, ct.byref(length)))
        cleanup.callback(free_attributes, attributes)
        allowed = (wt.HANDLE * len(handles))(*handles)
        checked(update_attribute(attributes, 0, 0x00020002, allowed, ct.sizeof(allowed), None, None))
        # PROC_THREAD_ATTRIBUTE_JOB_LIST attaches the renderer at creation,
        # even if the helper exits before CreateProcessW returns.
        jobs = (wt.HANDLE * 1)(job)
        checked(update_attribute(attributes, 0, 0x0002000D, jobs, ct.sizeof(jobs), None, None))
        startup = StartupInfo()
        startup.size = ct.sizeof(startup)
        startup.desktop = station_name.value + "\\" + name
        startup.flags = subprocess.STARTF_USESTDHANDLES
        startup.stdin, startup.stdout, startup.stderr = streams
        startup.attributes = ct.addressof(attributes)
        cmd = ct.create_unicode_buffer(subprocess.list2cmdline([str(executable), *args]))
        environment = ct.create_unicode_buffer("\0".join(f"{key}={value}" for key, value in sorted(env.items())) + "\0")
        flags = _winapi.CREATE_NO_WINDOW | 0x00000400 | 0x00080000  # Unicode env, extended startup.
        # The game may have development autoloads in its working directory.
        cwd = str(Path(env["SYSTEMROOT"]) / "System32")
        info = ProcessInfo()
        checked(create_process(str(executable), cmd, None, None, True, flags, environment, cwd,
                               ct.byref(startup), ct.byref(info)))
        process, thread = info.process, info.thread
        cleanup.callback(_winapi.CloseHandle, process)
        cleanup.callback(_winapi.CloseHandle, thread)
        # Closing the job also stops the renderer if the original game exits.
        which = _winapi.WaitForMultipleObjects([process, parent_handle], False, _winapi.INFINITE)
        return _winapi.GetExitCodeProcess(process) if which == 0 else 0


def main():
    kernel = ct.WinDLL("kernel32", use_last_error=True)
    query_image = bind(kernel, "QueryFullProcessImageNameW", wt.BOOL, wt.HANDLE, wt.DWORD,
                       wt.LPWSTR, ct.POINTER(wt.DWORD))
    # Resolve the live parent while holding its process handle. The caller
    # cannot supply an executable, scene, command, socket or working path.
    parent = _winapi.OpenProcess(0x1000 | _winapi.SYNCHRONIZE, False, os.getppid())
    try:
        size = wt.DWORD(32768)
        path = ct.create_unicode_buffer(size.value)
        checked(query_image(parent, 0, path, ct.byref(size)))
        game = Path(path.value).resolve(strict=True)
        if game.name.casefold() != "triggerononline.exe":
            return 2
        if game.parent != Path(sys.executable).resolve().parents[1]:
            return 2
        # The photographed appearance travels over anonymous pipes. The
        # studio uses the seat's graphics cache and has no lobby environment.
        env = {k: v for k, v in os.environ.items() if k.upper() in
               {"SYSTEMROOT", "WINDIR", "SYSTEMDRIVE", "APPDATA", "LOCALAPPDATA", "TEMP", "TMP", "USERPROFILE"}}
        clear_dll_dir = bind(kernel, "SetDllDirectoryW", wt.BOOL, wt.LPCWSTR)
        checked(clear_dll_dir(None))  # Avoid inheriting PyInstaller's private DLL search directory.
        pin = Path(__file__).with_name("group_studio_pin.gd").read_text(encoding="ascii")
        studio_sha = pin.split('const SHA256 := "', 1)[1].split('"', 1)[0]
        windows_home = Path(env["USERPROFILE"])
        with claim_renderer_home(windows_home) as home:
            if home != windows_home:
                # All persistent renderer data here is device graphics state.
                # The worker never needs the signed-in player's Godot directory.
                env.update(USERPROFILE=str(home), APPDATA=str(home / "AppData/Roaming"),
                           LOCALAPPDATA=str(home / "AppData/Local"))
            else:
                profile = Path(env["APPDATA"])
                install_for_worker(game.parent / "studio/group-shaders", profile, studio_sha)
                prepare_lazy_scene(profile)
            return run_on_studio_desktop(game, ["--audio-driver", "Dummy", "--log-file", "NUL",
                                         "--disable-vsync", "--max-fps", "0", "--", "--squad-studio-worker"], parent, env)
    finally:
        _winapi.CloseHandle(parent)
