# GPL-3.0-only, with an additional permission: LICENSE-SCOPE.md
"""Exercise the actual Windows desktop, pipes and lifetime of a squad photo process."""
from contextlib import ExitStack
import ctypes as ct
from ctypes import wintypes as wt
import json
import os
from pathlib import Path
from queue import Queue
import subprocess
import sys
from threading import Thread
import unittest

if os.name == "nt":
    import _winapi

# Windows venvs can interpose a redirector process. This fixture needs the
# renderer's real kernel parent to be the helper that owns its process job.
PYTHON = sys._base_executable


def current_desktop():
    user = ct.WinDLL("user32", use_last_error=True)
    kernel = ct.WinDLL("kernel32", use_last_error=True)
    kernel.GetCurrentThreadId.restype = wt.DWORD
    user.GetThreadDesktop.argtypes = [wt.DWORD]
    user.GetThreadDesktop.restype = wt.HANDLE
    user.GetUserObjectInformationW.argtypes = [wt.HANDLE, ct.c_int, ct.c_void_p, wt.DWORD, ct.POINTER(wt.DWORD)]
    user.GetUserObjectInformationW.restype = wt.BOOL
    name, needed = ct.create_unicode_buffer(256), wt.DWORD()
    desktop = user.GetThreadDesktop(kernel.GetCurrentThreadId())
    if not user.GetUserObjectInformationW(desktop, 2, name, ct.sizeof(name), ct.byref(needed)):
        raise ct.WinError(ct.get_last_error())
    return name.value


def run_fixture(mode):
    if mode in ("owner", "owner-at-creation"):
        return subprocess.call([PYTHON, __file__, mode.replace("owner", "helper")])
    if mode in ("helper", "helper-at-creation"):
        import squad_studio
        worker = "renderer"
        if mode == "helper-at-creation":
            worker = "wait-for-input"
            bind_api = squad_studio.bind

            def intercept(kernel, name, *signature):
                call = bind_api(kernel, name, *signature)
                if name != "CreateProcessW":
                    return call

                def mark_creation(*args):
                    result = call(*args)
                    if result:
                        info = ct.cast(args[-1], ct.POINTER(squad_studio.ProcessInfo)).contents
                        print(json.dumps({"desktop": "", "worker": info.pid, "helper": os.getpid()}), flush=True)
                        _winapi.WaitForSingleObject(parent, _winapi.INFINITE)
                    return result
                return mark_creation

            squad_studio.bind = intercept
        parent = _winapi.OpenProcess(_winapi.SYNCHRONIZE, False, os.getppid())
        try:
            return squad_studio.run_on_studio_desktop(Path(PYTHON), [__file__, worker], parent, os.environ.copy())
        finally:
            _winapi.CloseHandle(parent)
    if mode == "wait-for-input":
        sys.stdin.buffer.read(1)
        return 0
    if mode == "renderer":
        print(json.dumps({"desktop": current_desktop(), "worker": os.getpid(), "helper": os.getppid()}), flush=True)
        line = sys.stdin.buffer.readline()
        sys.stdout.buffer.write(line)
        sys.stderr.buffer.write(b"worker stderr")
        return 17
    raise ValueError(mode)


@unittest.skipUnless(os.name == "nt", "Windows window station and process job")
class SquadStudioProcess(unittest.TestCase):
    def setUp(self):
        self.stack = ExitStack()
        self.addCleanup(self.stack.close)

    def start_squad(self, mode="owner"):
        owner = subprocess.Popen([PYTHON, __file__, mode], stdin=subprocess.PIPE, stdout=subprocess.PIPE,
                                 stderr=subprocess.PIPE, creationflags=subprocess.CREATE_NO_WINDOW)
        def close_fixture():
            owner.stdin.close()
            if owner.poll() is None:
                owner.kill()
            owner.wait(timeout=5)
            owner.stdout.close()
            owner.stderr.close()
        self.stack.callback(close_fixture)
        lines = Queue()
        Thread(target=lambda: lines.put(owner.stdout.readline()), daemon=True).start()
        line = lines.get(timeout=10)
        if not line:
            self.fail("Renderer did not start: " + owner.stderr.read().decode(errors="replace"))
        receipt = json.loads(line)
        handles = {}
        for name in ("worker", "helper"):
            handle = _winapi.OpenProcess(1 | _winapi.SYNCHRONIZE, False, receipt[name])
            handles[name] = handle
            self.stack.callback(self.close_process, handle)
        return owner, receipt["desktop"], handles

    @staticmethod
    def close_process(handle):
        try:
            if _winapi.WaitForSingleObject(handle, 0) != _winapi.WAIT_OBJECT_0:
                try:
                    _winapi.TerminateProcess(handle, 1)
                except PermissionError:
                    # A closing fixture job may already be terminating the process.
                    if _winapi.WaitForSingleObject(handle, 5000) != _winapi.WAIT_OBJECT_0:
                        raise
                _winapi.WaitForSingleObject(handle, 5000)
        finally:
            _winapi.CloseHandle(handle)

    def test_two_clients_get_separate_desktops_and_keep_binary_pipes(self):
        left, left_desktop, _ = self.start_squad()
        right, right_desktop, _ = self.start_squad()
        self.assertNotEqual(left_desktop, right_desktop)
        for owner, desktop in ((left, left_desktop), (right, right_desktop)):
            self.assertTrue(desktop.startswith("TriggerOnStudio_"), desktop)
            self.assertNotEqual(desktop, current_desktop())
            payload = b"photo: \xff\x00\n"
            output, error = owner.communicate(payload, timeout=5)
            self.assertEqual(output, payload)
            self.assertEqual(error, b"worker stderr")
            self.assertEqual(owner.returncode, 17)

    def test_abrupt_helper_exit_terminates_renderer(self):
        _, _, handles = self.start_squad()
        _winapi.TerminateProcess(handles["helper"], 1)
        self.assertEqual(_winapi.WaitForSingleObject(handles["worker"], 3000), _winapi.WAIT_OBJECT_0)

    def test_helper_exit_at_process_creation_terminates_renderer(self):
        _, _, handles = self.start_squad("owner-at-creation")
        _winapi.TerminateProcess(handles["helper"], 1)
        self.assertEqual(_winapi.WaitForSingleObject(handles["worker"], 3000), _winapi.WAIT_OBJECT_0)

    def test_abrupt_game_exit_terminates_helper_and_renderer(self):
        owner, _, handles = self.start_squad()
        owner.kill()
        for handle in handles.values():
            self.assertEqual(_winapi.WaitForSingleObject(handle, 3000), _winapi.WAIT_OBJECT_0)


if __name__ == "__main__":
    if len(sys.argv) == 2 and sys.argv[1] in ("owner", "helper", "renderer", "owner-at-creation", "helper-at-creation", "wait-for-input"):
        sys.exit(run_fixture(sys.argv[1]))
    unittest.main()
