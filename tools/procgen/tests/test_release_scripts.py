"""The release scripts behind .github/workflows/release.yml (M9-T17, T18): the tag check, the Linux tarball's layout, the
AppImage, the checksums with GitHub's size limit and the glibc floor. They are Linux scripts, so the tests run on Linux only.
The macOS release (M9-T28): its preset and signing script's refusals; signing itself needs the maintainer's keychain."""

from __future__ import annotations

import os
import shutil
import subprocess
import sys
import tarfile
import tempfile
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[3]
EXE = "B5-Space-Combat-Sim.x86_64"
LIB = "libscs_native.so"


def run(script: str, *args: object) -> subprocess.CompletedProcess:
    return subprocess.run(
        ["bash", str(ROOT / "scripts" / script), *map(str, args)], capture_output=True, text=True, check=False
    )


@unittest.skipUnless(sys.platform.startswith("linux"), "the release scripts run on Linux")
class ReleaseScriptTest(unittest.TestCase):
    def setUp(self) -> None:
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.tmp = Path(tmp.name)

    def project(self, version: str | None, newline: str = "\n") -> Path:
        lines = ["[application]", "", 'config/name="space-combat-sim"']
        if version is not None:
            lines.append(f'config/version="{version}"')
        path = self.tmp / "project.godot"
        path.write_bytes((newline.join(lines) + newline).encode())
        return path


class TagCheckTests(ReleaseScriptTest):
    def test_the_matching_tag_passes_and_prints_the_version(self) -> None:
        result = run("check_release_tag.sh", "v1.2.3", self.project("1.2.3"))
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(result.stdout.strip(), "1.2.3")

    def test_another_version_fails_and_names_both(self) -> None:
        result = run("check_release_tag.sh", "v0.7.0", self.project("0.9.0"))
        self.assertEqual(result.returncode, 1)
        self.assertIn("v0.7.0", result.stderr)
        self.assertIn("v0.9.0", result.stderr)

    def test_a_tag_that_only_resembles_the_version_fails(self) -> None:
        for tag in ("0.9.0", "v0.9.0-rc1", "v0.9", "vv0.9.0"):
            self.assertEqual(run("check_release_tag.sh", tag, self.project("0.9.0")).returncode, 1, tag)

    def test_a_project_without_a_version_fails(self) -> None:
        result = run("check_release_tag.sh", "v1.0.0", self.project(None))
        self.assertEqual(result.returncode, 1)
        self.assertIn("config/version", result.stderr)

    def test_windows_line_ends_do_not_matter(self) -> None:
        self.assertEqual(run("check_release_tag.sh", "v1.2.3", self.project("1.2.3", "\r\n")).returncode, 0)

    def test_the_projects_own_version_is_read(self) -> None:
        text = (ROOT / "project.godot").read_text(encoding="utf-8")
        version = text.split('config/version="', 1)[1].split('"', 1)[0]
        self.assertEqual(run("check_release_tag.sh", f"v{version}").returncode, 0)


class TarballTests(ReleaseScriptTest):
    NAME = "B5-Space-Combat-Sim-1.2.3-linux-x86_64"

    def export(self, *names: str) -> Path:
        folder = self.tmp / "export"
        folder.mkdir(exist_ok=True)
        for name in names:
            (folder / name).write_bytes(name.encode())
        return folder

    def pack(self, export: Path) -> subprocess.CompletedProcess:
        return run("pack_linux_release.sh", export, self.tmp / "out", self.project("1.2.3"))

    def test_the_tarball_holds_one_folder_with_the_game_and_its_library(self) -> None:
        result = self.pack(self.export(EXE, LIB, "leftover.log"))
        self.assertEqual(result.returncode, 0, result.stderr)
        with tarfile.open(self.tmp / "out" / f"{self.NAME}.tar.gz") as tar:
            members = {m.name: m for m in tar.getmembers()}
        self.assertEqual(sorted(members), sorted([self.NAME, f"{self.NAME}/{LIB}", f"{self.NAME}/{EXE}"]))
        self.assertTrue(members[f"{self.NAME}/{EXE}"].mode & 0o111, "the game stays executable")
        self.assertEqual({(m.uid, m.gid) for m in members.values()}, {(0, 0)})

    def test_a_second_run_replaces_the_tarball_and_leaves_nothing_else(self) -> None:
        export = self.export(EXE, LIB)
        self.pack(export)
        self.assertEqual(self.pack(export).returncode, 0)
        self.assertEqual(os.listdir(self.tmp / "out"), [f"{self.NAME}.tar.gz"])

    def test_a_missing_library_fails_without_a_tarball(self) -> None:
        result = self.pack(self.export(EXE))
        self.assertEqual(result.returncode, 1)
        self.assertIn(LIB, result.stderr)
        self.assertFalse((self.tmp / "out" / f"{self.NAME}.tar.gz").exists())


class ChecksumTests(ReleaseScriptTest):
    def folder(self) -> Path:
        folder = self.tmp / "dist"
        folder.mkdir()
        (folder / "game.tar.gz").write_bytes(b"linux")
        (folder / "game.zip").write_bytes(b"windows")
        return folder

    def test_every_file_is_listed_by_name_and_verifies(self) -> None:
        folder = self.folder()
        for _ in range(2):  # a rerun must not sum the previous list
            result = run("release_checksums.sh", folder)
            self.assertEqual(result.returncode, 0, result.stderr)
        sums = (folder / "SHA256SUMS").read_text(encoding="utf-8").splitlines()
        self.assertEqual([line.split("  ")[1] for line in sums], ["game.tar.gz", "game.zip"])
        subprocess.run(["sha256sum", "--check", "--quiet", "SHA256SUMS"], cwd=folder, check=True)

    def test_a_file_of_two_gigabytes_fails_with_its_size(self) -> None:
        folder = self.folder()
        with open(folder / "huge.bin", "wb") as huge:
            huge.truncate(2_000_000_000)  # sparse: no disk space used
        result = run("release_checksums.sh", folder)
        self.assertEqual(result.returncode, 1)
        self.assertIn("huge.bin", result.stderr)
        self.assertIn("2000000000", result.stderr)
        self.assertFalse((folder / "SHA256SUMS").exists())

    def test_an_empty_folder_fails(self) -> None:
        (self.tmp / "empty").mkdir()
        self.assertEqual(run("release_checksums.sh", self.tmp / "empty").returncode, 1)


@unittest.skipUnless(shutil.which("objdump"), "needs binutils")
class GlibcFloorTests(ReleaseScriptTest):
    def test_a_binary_within_the_limit_passes_and_one_above_it_fails(self) -> None:
        binary = shutil.which("ls")
        passed = run("check_glibc_floor.sh", "99.0", binary)
        self.assertEqual(passed.returncode, 0, passed.stderr)
        failed = run("check_glibc_floor.sh", "2.0", binary)
        self.assertEqual(failed.returncode, 1)
        self.assertIn("GLIBC_", failed.stderr)

    def test_a_file_that_imports_nothing_from_glibc_fails(self) -> None:
        # A broken or wrong file must not read as "floor fine".
        other = self.tmp / "not_a_binary"
        other.write_text("text", encoding="utf-8")
        self.assertEqual(run("check_glibc_floor.sh", "99.0", other).returncode, 1)


class AppImageTests(ReleaseScriptTest):
    """build_appimage.sh (M9-T18): the packing itself needs the pinned appimagetool under .tools/appimage/ (setup_appimagetool.sh
    downloads it), so those tests skip where it is not installed; the failure paths and the pins need nothing."""

    TOOLS = sorted((ROOT / ".tools" / "appimage").glob("appimagetool-*/squashfs-root/AppRun"))
    ICON = ROOT / "assets" / "generated" / "app_icon" / "icon.png"

    def build(self, export: Path) -> subprocess.CompletedProcess:
        return run("build_appimage.sh", export, self.tmp / "out", self.project("1.2.3"))

    def export(self, *names: str) -> Path:
        folder = self.tmp / "export"
        folder.mkdir(exist_ok=True)
        for name in names:
            (folder / name).write_bytes(name.encode())
        return folder

    def test_a_missing_executable_fails_without_an_appimage(self) -> None:
        result = self.build(self.export(LIB))
        self.assertEqual(result.returncode, 1)
        self.assertIn(EXE, result.stderr)
        self.assertFalse(list((self.tmp / "out").glob("*.AppImage")) if (self.tmp / "out").exists() else [])

    def test_the_pinned_versions_and_hashes_are_recorded_in_third_party(self) -> None:
        script = (ROOT / "scripts" / "setup_appimagetool.sh").read_text(encoding="utf-8")
        docs = (ROOT / "docs" / "third-party.md").read_text(encoding="utf-8")
        for name in ("TOOL_VERSION", "TOOL_SHA256", "RUNTIME_VERSION", "RUNTIME_SHA256"):
            value = script.split(f'{name}="', 1)[1].split('"', 1)[0]
            self.assertIn(value, docs, f"{name} {value} is pinned in the script but not in docs/third-party.md")

    @unittest.skipUnless(TOOLS and ICON.is_file() and shutil.which("file"), "needs the installed appimagetool and the icon")
    def test_the_appimage_holds_the_game_its_library_and_no_other_library(self) -> None:
        result = self.build(self.export(EXE, LIB))
        self.assertEqual(result.returncode, 0, result.stderr)
        image = self.tmp / "out" / "B5-Space-Combat-Sim-1.2.3-x86_64.AppImage"
        self.assertTrue(os.access(image, os.X_OK))
        self.assertEqual(os.listdir(self.tmp / "out"), [image.name])
        # --appimage-extract needs no FUSE, so the check runs anywhere.
        subprocess.run([image, "--appimage-extract"], cwd=self.tmp, check=True, capture_output=True)
        root = self.tmp / "squashfs-root"
        files = sorted(str(p.relative_to(root)) for p in root.rglob("*") if p.is_file() or p.is_symlink())
        self.assertEqual(
            files,
            sorted([
                ".DirIcon",
                "AppRun",
                "space-combat-sim.desktop",
                "space-combat-sim.png",
                f"usr/bin/{LIB}",
                f"usr/bin/{EXE}",
                "usr/share/icons/hicolor/256x256/apps/space-combat-sim.png",
            ]),
        )
        desktop = (root / "space-combat-sim.desktop").read_text(encoding="utf-8")
        self.assertIn("Exec=" + EXE, desktop)
        self.assertIn("\nName=B5 Space Combat Sim\n", desktop)
        self.assertIn("X-AppImage-Version=1.2.3", (root / "space-combat-sim.desktop").read_text(encoding="utf-8"))


class WorkflowTests(unittest.TestCase):
    """Text checks only: CI's Python has no YAML reader."""

    @classmethod
    def setUpClass(cls) -> None:
        cls.text = (ROOT / ".github" / "workflows" / "release.yml").read_text(encoding="utf-8")

    def test_only_a_version_tag_or_a_manual_run_starts_it(self) -> None:
        triggers = self.text.split("\non:\n", 1)[1].split("\npermissions:", 1)[0]
        self.assertIn('tags: ["v*"]', triggers)
        self.assertIn("workflow_dispatch:", triggers)
        for other in ("branches", "pull_request", "schedule"):
            self.assertNotIn(other, triggers)

    def test_it_runs_the_release_scripts_and_only_drafts(self) -> None:
        for script in (
            "check_release_tag.sh",
            "pack_linux_release.sh",
            "build_appimage.sh",
            "check_glibc_floor.sh",
            "release_checksums.sh",
        ):
            self.assertIn(f"scripts/{script}", self.text)
        self.assertIn("gh release create", self.text)
        self.assertIn("--draft", self.text)

    def test_every_local_action_it_uses_exists(self) -> None:
        for name in ("ci.yml", "release.yml"):
            text = (ROOT / ".github" / "workflows" / name).read_text(encoding="utf-8")
            for line in text.splitlines():
                if "uses: ./" in line:
                    action = line.split("uses: ./", 1)[1].strip()
                    self.assertTrue((ROOT / action / "action.yml").is_file(), f"{name}: {action}")


def preset(name: str) -> dict[str, str]:
    """One export preset's keys and options from export_presets.cfg, as raw strings."""
    sections: dict[str, dict[str, str]] = {}
    current: dict[str, str] = {}
    for line in (ROOT / "export_presets.cfg").read_text(encoding="utf-8").splitlines():
        if line.startswith("["):
            current = sections.setdefault(line.strip("[]").removesuffix(".options"), {})
        elif "=" in line:
            key, value = line.split("=", 1)
            current[key] = value.strip('"')
    for values in sections.values():
        if values.get("name") == name:
            return values
    raise AssertionError(f"no preset {name}")


class DisplayNameTests(unittest.TestCase):
    """Q14 (M9-T30): the files and the Windows properties carry the display name; the settings folder keeps the project name."""

    def test_the_project_name_stays_so_user_data_does_not_move(self) -> None:
        text = (ROOT / "project.godot").read_text(encoding="utf-8")
        self.assertIn('config/name="space-combat-sim"', text.splitlines())

    def test_the_exports_are_named_for_the_display_name(self) -> None:
        self.assertEqual(preset("Linux release")["export_path"], "build/release/B5-Space-Combat-Sim.x86_64")
        windows = preset("Windows release")
        self.assertEqual(windows["export_path"], "build/windows/B5-Space-Combat-Sim.exe")
        self.assertEqual(windows["application/product_name"], "B5 Space Combat Sim")
        self.assertTrue(windows["application/file_description"].startswith("B5 Space Combat Sim"))


class MacPresetTests(unittest.TestCase):
    def test_the_mac_preset_is_arm64_and_leaves_signing_to_the_script(self) -> None:
        mac = preset("macOS release")
        self.assertEqual(mac["platform"], "macOS")
        self.assertEqual(mac["binary_format/architecture"], "arm64")
        self.assertEqual(mac["codesign/codesign"], "0")
        self.assertEqual(mac["notarization/notarization"], "0")
        self.assertEqual(mac["export_path"], "build/macos/B5 Space Combat Sim.app")
        self.assertEqual(mac["application/icon"], "res://assets/generated/app_icon/icon.png")

    def test_it_shares_the_windows_filters_and_copyright(self) -> None:
        mac, windows = preset("macOS release"), preset("Windows release")
        for key in ("export_filter", "include_filter", "exclude_filter", "application/copyright", "script_export_mode"):
            self.assertEqual(mac[key], windows[key], key)

    def test_only_macos_imports_etc2_astc(self) -> None:
        text = (ROOT / "project.godot").read_text(encoding="utf-8")
        lines = [line for line in text.splitlines() if "import_etc2_astc" in line]
        self.assertEqual(lines, ["textures/vram_compression/import_etc2_astc.macos=true"])


@unittest.skipUnless(sys.platform == "darwin", "the signing script runs on macOS")
class SignMacTests(unittest.TestCase):
    def setUp(self) -> None:
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.tmp = Path(tmp.name)

    def test_it_needs_an_app_and_a_dmg_path(self) -> None:
        self.assertEqual(run("sign_macos.sh").returncode, 2)
        self.assertEqual(run("sign_macos.sh", self.tmp).returncode, 2)

    def test_a_folder_that_is_no_app_bundle_fails_before_signing(self) -> None:
        result = run("sign_macos.sh", self.tmp, self.tmp / "x.dmg")
        self.assertEqual(result.returncode, 1)
        self.assertIn("not an app bundle", result.stderr)
        self.assertFalse((self.tmp / "x.dmg").exists())


@unittest.skipUnless(sys.platform.startswith("linux"), "the scripts run on Linux here")
class NativeBuildStampTests(unittest.TestCase):
    """build_native.sh rebuilds when native/ changed and also when the Godot pin or binary did (api-custom makes the bindings
    from the engine), and the Windows cross-build refuses until setup_xwin.sh has run with its license flag. Runs a
    copy of the script in a scratch project with a stand-in cargo, so nothing is built."""

    SCRIPTS = ("build_native.sh", "native_lib_name.sh", "lib_platform.sh", "xwin_env.sh", "setup_xwin.sh")

    def setUp(self) -> None:
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.root = Path(tmp.name)
        (self.root / "scripts").mkdir()
        for name in self.SCRIPTS:
            shutil.copy2(ROOT / "scripts" / name, self.root / "scripts" / name)
        self.pin("4.8-stable")
        (self.root / "native" / "src").mkdir(parents=True)
        self.source = self.root / "native" / "src" / "lib.rs"
        self.source.write_text("// lib\n")
        os.utime(self.source, (1_000_000, 1_000_000))
        fake = self.root / "fakebin"
        fake.mkdir()
        # The stand-in cargo "builds" by writing the library where cargo would, and counts its runs.
        (fake / "cargo").write_text(
            '#!/bin/sh\nmkdir -p "$CARGO_TARGET_DIR/release"\necho lib > "$CARGO_TARGET_DIR/release/libscs_native.so"\n'
            'echo run >> "$CARGO_TARGET_DIR/cargo_runs"\n'
        )
        (fake / "rustup").write_text("#!/bin/sh\nexit 0\n")
        for tool in ("cargo", "rustup"):
            (fake / tool).chmod(0o755)
        self.env = {
            "PATH": f"{fake}:/usr/bin:/bin",
            "HOME": str(self.root),
            "CARGO_TARGET_DIR": str(self.root / "target"),
            "GODOT4_BIN": "/opt/godot-a",
        }

    def pin(self, version: str) -> None:
        (self.root / "scripts" / "setup_godot.sh").write_text(f'GODOT_VERSION="{version}"\n')

    def native(self, *args: str, **env: str) -> subprocess.CompletedProcess:
        return subprocess.run(
            ["bash", str(self.root / "scripts" / "build_native.sh"), *args],
            env={**self.env, **env}, capture_output=True, text=True, check=False,
        )

    def cargo_runs(self) -> int:
        runs = self.root / "target" / "cargo_runs"
        return len(runs.read_text().splitlines()) if runs.exists() else 0

    def test_a_missing_library_is_built_then_up_to_date(self) -> None:
        self.assertEqual(self.native("--check").returncode, 1)
        result = self.native()
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertTrue((self.root / "bin" / "libscs_native.so").is_file())
        self.assertEqual(self.native("--check").returncode, 0)
        self.assertIn("up to date", self.native().stdout)
        self.assertEqual(self.cargo_runs(), 1)

    def test_an_engine_bump_alone_rebuilds(self) -> None:
        self.assertEqual(self.native().returncode, 0)
        self.pin("4.8.1-stable")
        self.assertEqual(self.native("--check").returncode, 1)
        self.assertEqual(self.native().returncode, 0)
        self.assertEqual(self.native("--check").returncode, 0)
        self.assertEqual(self.cargo_runs(), 2)

    def test_another_engine_binary_rebuilds(self) -> None:
        self.assertEqual(self.native().returncode, 0)
        self.assertEqual(self.native("--check", GODOT4_BIN="/opt/godot-b").returncode, 1)

    def test_a_changed_source_rebuilds(self) -> None:
        self.assertEqual(self.native().returncode, 0)
        os.utime(self.source, None)
        os.utime(self.root / "bin" / "libscs_native.so", (1_000_000, 1_000_000))
        self.assertEqual(self.native("--check").returncode, 1)

    def test_the_windows_build_checks_its_own_library(self) -> None:
        self.assertEqual(self.native().returncode, 0)
        self.assertEqual(self.native("--check", "--target", "windows").returncode, 1)
        self.assertEqual(self.native("--target", "linux").returncode, 2)

    def test_the_windows_build_needs_the_license_flag_first(self) -> None:
        result = self.native("--target", "windows")
        self.assertEqual(result.returncode, 1)
        self.assertIn("setup_xwin.sh --accept-license", result.stderr)
        self.assertEqual(self.cargo_runs(), 0)
        setup = subprocess.run(
            ["bash", str(self.root / "scripts" / "setup_xwin.sh")], env=self.env, capture_output=True, text=True, check=False
        )
        self.assertEqual(setup.returncode, 2)
        self.assertIn("go.microsoft.com", setup.stderr)
        self.assertFalse((self.root / ".tools" / "xwin").exists())


if __name__ == "__main__":
    unittest.main()
