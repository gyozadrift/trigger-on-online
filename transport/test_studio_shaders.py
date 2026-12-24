# GPL-3.0-only, with an additional permission: LICENSE-SCOPE.md
import hashlib
import json
import os
from pathlib import Path
import struct
import tempfile
import unittest

from studio_shaders import claim_renderer_home, install_for_worker, prepare_lazy_scene, renderer_guard, renderer_homes


class PreparedShaders(unittest.TestCase):
    def setUp(self):
        directory = tempfile.TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        base = Path(directory.name)
        self.install = base / "installed" / "studio" / "group-shaders"
        self.install.mkdir(parents=True)
        self.profile = base / "new-seat"
        self.profile.mkdir()
        self.cache = self.profile / "Godot/app_userdata/Trigger On Online/shader_cache"
        self.path = "SceneShaderGLES3/" + "a"*64 + "/" + "b"*40 + ".cache"
        self.data = struct.pack("<4sIIIQII", b"GLSC", 3, 1, 1, 0, 4, 1) + b"test"
        self.sha = hashlib.sha256(self.data).hexdigest()
        self.meta = {"size":len(self.data), "sha256":self.sha}
        self.studio = "1"*64
        self.manifest({self.path:self.meta})
        (self.install / (self.sha + ".cache")).write_bytes(self.data)

    def manifest(self, files):
        (self.install / "manifest.json").write_text(json.dumps({
            "version":1, "godot":"4.7.2", "studio_sha256":self.studio, "files":files}))

    @unittest.skipUnless(os.name == "nt", "Windows graphics worker")
    def test_two_workers_reuse_independent_prepared_homes(self):
        with claim_renderer_home(self.profile) as unprepared:
            self.assertEqual(unprepared, self.profile)
        first, second = renderer_homes(self.profile, create=True)
        with renderer_guard(first) as installing, claim_renderer_home(self.profile) as during_install:
            self.assertTrue(installing)
            self.assertEqual(during_install, second)
        with claim_renderer_home(self.profile) as a, claim_renderer_home(self.profile) as b:
            self.assertEqual((a, b), (first, second))
            with claim_renderer_home(self.profile) as overflow:
                self.assertEqual(overflow, self.profile)
        with claim_renderer_home(self.profile) as next_worker:
            self.assertEqual(next_worker, first)

    def test_roster_preparation_only_installs_canvas_programs(self):
        canvas = self.path.replace("SceneShaderGLES3", "CanvasShaderGLES3")
        self.manifest({self.path:self.meta, canvas:self.meta})
        install_for_worker(self.install, self.profile, self.studio, canvas_only=True)
        self.assertEqual((self.cache / canvas).read_bytes(), self.data)
        self.assertFalse((self.cache / self.path).exists())

    def test_cold_profile_receives_only_the_prepared_program(self):
        install_for_worker(self.install, self.profile, self.studio)
        self.assertEqual((self.cache / self.path).read_bytes(), self.data)
        # Godot may have cached more specializations on this adapter since installation.
        (self.cache / self.path).write_bytes(b"locally extended")
        install_for_worker(self.install, self.profile, self.studio)
        self.assertEqual((self.cache / self.path).read_bytes(), b"locally extended")

    def test_corrupt_mismatched_and_out_of_tree_programs_are_ignored(self):
        install_for_worker(self.install, self.profile, "2"*64)
        self.assertFalse((self.cache / self.path).exists())
        (self.install / (self.sha + ".cache")).write_bytes(b"X"*len(self.data))
        self.manifest({self.path:self.meta, "../../../../unapproved":self.meta})
        install_for_worker(self.install, self.profile, self.studio)
        self.assertFalse(any(p.is_file() for p in self.profile.rglob("*")))
        self.manifest({self.path:self.meta})
        install_for_worker(self.install, self.profile, self.studio)
        self.assertFalse((self.cache / self.path).exists())

    def test_truncated_program_is_ignored_even_if_its_digest_matches(self):
        data = self.data[:-1]
        sha = hashlib.sha256(data).hexdigest()
        (self.install / (sha + ".cache")).write_bytes(data)
        self.manifest({self.path:{"size":len(data), "sha256":sha}})
        install_for_worker(self.install, self.profile, self.studio)
        self.assertFalse((self.cache / self.path).exists())

    def test_unprepared_renderer_compiles_scene_variants_on_first_use(self):
        family = self.cache / "SceneShaderGLES3" / ("c" * 64)
        family.mkdir(parents=True)
        active = family / "f2e328ac8a780a17a0c65e242b0c8bc4fc063f03.cache"
        prepare_lazy_scene(self.profile)
        self.assertEqual(active.read_bytes(), struct.pack("<4s6I", b"GLSC", 3, 4, 0, 0, 0, 0))
        active.write_bytes(b"compiled on this GPU")
        prepare_lazy_scene(self.profile)
        self.assertEqual(active.read_bytes(), b"compiled on this GPU")

    def test_changed_driver_keeps_current_program_and_can_compile_on_demand(self):
        family = self.cache / "SceneShaderGLES3" / ("c" * 64)
        family.mkdir(parents=True)
        native = family / ("d" * 40 + ".cache")
        native.write_bytes(b"compiled on the current driver")
        install_for_worker(self.install, self.profile, self.studio)
        prepare_lazy_scene(self.profile)
        self.assertFalse((self.cache / self.path).parent.exists())
        self.assertEqual(native.read_bytes(), b"compiled on the current driver")
        tables = [path.read_bytes() for path in family.glob("*.cache") if path != native]
        self.assertEqual(tables, [struct.pack("<4s6I", b"GLSC", 3, 4, 0, 0, 0, 0)] * 14)

    def test_unknown_active_engine_family_is_left_alone(self):
        scene = self.cache / "SceneShaderGLES3"
        for name in ("a" * 64, "b" * 64):
            (scene / name).mkdir(parents=True)
        prepare_lazy_scene(self.profile)
        self.assertFalse(any(scene.rglob("*.cache")))
