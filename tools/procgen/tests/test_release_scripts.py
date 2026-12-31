"""The release scripts behind .github/workflows/release.yml (M9-T17, T18): the tag check, the Linux tarball's layout, the
AppImage, the checksums with GitHub's size limit and the glibc floor. They are Linux scripts, so the tests run on Linux only.
The Windows installer's script and .iss.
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
BASH = shutil.which("bash") or "bash"  # the full path: on Windows a bare "bash" can resolve to System32's WSL stub


def run(script: str, *args: object) -> subprocess.CompletedProcess:
    return subprocess.run(
        [BASH, str(ROOT / "scripts" / script), *map(str, args)], capture_output=True, text=True, check=False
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


@unittest.skipUnless((ROOT / "assets" / "generated" / "app_icon" / "icon.png").is_file(), "needs the generated icon")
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
        self.assertEqual(sorted(members), sorted([self.NAME, f"{self.NAME}/{LIB}", f"{self.NAME}/{EXE}", f"{self.NAME}/space-combat-sim.png"]))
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
        project = (ROOT / "project.godot").read_text(encoding="utf-8")
        window = project.split('config/name="', 1)[1].split('"', 1)[0]
        self.assertIn(f"\nStartupWMClass={window}\n", desktop, "the name the window gives itself")
        self.assertIn("X-AppImage-Version=1.2.3", (root / "space-combat-sim.desktop").read_text(encoding="utf-8"))


class InstallerTests(unittest.TestCase):
    """The Windows installer (packaging/windows/installer.iss). Inno Setup runs on Windows only, so these check what the script
    and the .iss name; release.yml builds, installs and removes it."""

    ISS = ROOT / "packaging" / "windows" / "installer.iss"
    LIST = ROOT / "packaging" / "windows" / "installed-files.txt"
    EXPORT = ("B5-Space-Combat-Sim.exe", "B5-Space-Combat-Sim.console.exe", "B5-Space-Combat-Sim.pck", "scs_native.dll")

    def section(self, name: str) -> list[str]:
        text = self.ISS.read_text(encoding="utf-8")
        body = text.split(f"\n[{name}]\n", 1)[1].split("\n[", 1)[0]
        return [line for line in body.splitlines() if line and not line.startswith(";")]

    def sources(self) -> dict[str, str]:
        """The [Files] entries: what each is installed as, and its source."""
        out = {}
        for line in self.section("Files"):
            source = line.split('Source: "', 1)[1].split('"', 1)[0]
            source = source.replace("{#AppExe}", "B5-Space-Combat-Sim.exe").replace("{#FileList}", "installed-files.txt")
            name = line.split('DestName: "', 1)[1].split('"', 1)[0] if "DestName:" in line else source.rsplit("\\", 1)[-1]
            out[name] = source
        return out

    def test_the_files_it_takes_exist(self) -> None:
        text = self.ISS.read_text(encoding="utf-8")
        for source in self.sources().values():
            if source.startswith("{#Repo}"):
                self.assertTrue((ROOT / source.removeprefix("{#Repo}")).is_file(), source)
        # The icons are generated assets: the recipe that makes them, not the files, is what the repository holds.
        self.assertIn("SetupIconFile={#Repo}assets\\generated\\app_icon\\icon.ico", text)
        self.assertTrue((ROOT / "tools" / "procgen" / "assets" / "app_icon.py").is_file())

    def test_the_installed_list_names_exactly_what_it_installs(self) -> None:
        """The list is what an upgrade deletes dropped files by: a file missing from it would stay behind forever."""
        self.assertEqual(sorted(self.LIST.read_text(encoding="utf-8").split()), sorted(self.sources()))
        self.assertEqual([n for n, s in self.sources().items() if s.startswith("{#ExportDir}")], list(self.EXPORT))

    def test_the_export_does_not_pack_the_installer_folder(self) -> None:
        """The presets pack every *.txt, and the list of installed files is one."""
        self.assertTrue((ROOT / "packaging" / ".gdignore").is_file())

    def test_it_asks_for_the_folder_and_the_shortcuts_and_nothing_else(self) -> None:
        setup = self.section("Setup")
        for line in ("DisableWelcomePage=yes", "DisableDirPage=auto", "DisableProgramGroupPage=yes", "DisableReadyPage=yes"):
            self.assertIn(line, setup)
        self.assertFalse([k for k in setup if k.startswith(("LicenseFile", "InfoBeforeFile", "InfoAfterFile", "DisableFinishedPage"))])
        self.assertLessEqual({"LICENSE.txt", "DISCLAIMER.txt"}, set(self.sources()), "installed beside the game instead")
        self.assertEqual(self.section("Tasks"), ['Name: "startmenuicon"; Description: "Start menu shortcut"',
                                                 'Name: "desktopicon"; Description: "Desktop shortcut"; Flags: unchecked'])

    def test_each_shortcut_follows_its_box_and_an_unticked_one_is_deleted(self) -> None:
        text = self.ISS.read_text(encoding="utf-8")
        icons = self.section("Icons")
        self.assertEqual(len(icons), 2)
        for line, folder, task in zip(icons, ("autoprograms", "autodesktop"), ("startmenuicon", "desktopicon")):
            self.assertIn(f'Name: "{{{folder}}}\\{{#AppTitle}}"', line)
            self.assertTrue(line.endswith(f"Tasks: {task}"), line)
            self.assertIn(f"if not WizardIsTaskSelected('{task}') then\n"
                          f"    DeleteFile(ExpandConstant('{{{folder}}}\\{{#AppTitle}}.lnk'));", text)

    def test_it_installs_per_user_and_keeps_its_id(self) -> None:
        setup = self.section("Setup")
        for line in ("AppId={{0757C08E-79BB-4BAF-9E9B-871C2891A10D}", "PrivilegesRequired=lowest",
                     "ArchitecturesAllowed=x64compatible", "CloseApplications=yes"):
            self.assertIn(line, setup)
        self.assertIn("AppVersion={#AppVersion}", setup)

    def test_nothing_it_deletes_reaches_outside_the_program_folder(self) -> None:
        text = self.ISS.read_text(encoding="utf-8")
        for section in ("\n[InstallDelete]", "\n[UninstallDelete]", "{userappdata}", "DelTree"):
            self.assertNotIn(section, text)

    def test_the_pinned_inno_setup_is_recorded_in_third_party(self) -> None:
        script = (ROOT / "scripts" / "setup_innosetup.sh").read_text(encoding="utf-8")
        docs = (ROOT / "docs" / "third-party.md").read_text(encoding="utf-8")
        for name in ("INNO_VERSION", "INNO_SHA256"):
            value = script.split(f'{name}="', 1)[1].split('"', 1)[0]
            self.assertIn(value, docs, f"{name} {value} is pinned in the script but not in docs/third-party.md")

    def test_only_a_release_builds_it(self) -> None:
        action = (ROOT / ".github" / "actions" / "windows-release" / "action.yml").read_text(encoding="utf-8")
        self.assertIn('default: "false"', action)
        release = (ROOT / ".github" / "workflows" / "release.yml").read_text(encoding="utf-8")
        self.assertIn('installer: "true"', release)
        self.assertIn("B5-Space-Combat-Sim-*-windows-x86_64-setup.exe", release)
        self.assertNotIn("installer:", (ROOT / ".github" / "workflows" / "ci.yml").read_text(encoding="utf-8"))


@unittest.skipUnless(sys.platform.startswith("linux"), "the release scripts run on Linux")
class InstallerScriptTest(ReleaseScriptTest):
    """build_windows_installer.sh with a stand-in compiler, and the pinned download."""

    ICONS = ROOT / "assets" / "generated" / "app_icon"

    def build(self, compiled_bytes: int, *names: str) -> subprocess.CompletedProcess:
        export = self.tmp / "export"
        export.mkdir(exist_ok=True)
        for name in names:
            (export / name).write_bytes(name.encode())
        # A compiler that records its arguments and writes a sparse file of the asked size where /O and /F say.
        iscc = self.tmp / "iscc.sh"
        iscc.write_text(
            "#!/usr/bin/env bash\n"
            f'printf "%s\\n" "$@" > "{self.tmp}/args"\n'
            f'truncate -s {compiled_bytes} "{self.tmp}/out/B5-Space-Combat-Sim-1.2.3-windows-x86_64-setup.exe"\n'
        )
        iscc.chmod(0o755)
        return subprocess.run(
            [BASH, str(ROOT / "scripts" / "build_windows_installer.sh"), str(export), str(self.tmp / "out"),
             str(self.project("1.2.3"))],
            capture_output=True, text=True, check=False, env={**os.environ, "ISCC": str(iscc)},
        )

    def test_a_missing_file_of_the_export_stops_it(self) -> None:
        result = self.build(10, *InstallerTests.EXPORT[:-1])
        self.assertEqual(result.returncode, 1)
        self.assertIn("scs_native.dll", result.stderr)
        self.assertFalse((self.tmp / "args").exists())

    @unittest.skipUnless((ICONS / "icon.ico").is_file() and (ICONS / "icon.png").is_file(), "needs the generated icon")
    def test_the_compiler_gets_the_projects_version_and_the_file_is_named_for_it(self) -> None:
        result = self.build(10, *InstallerTests.EXPORT)
        self.assertEqual(result.returncode, 0, result.stderr)
        args = (self.tmp / "args").read_text().splitlines()
        self.assertIn("/DAppVersion=1.2.3", args)
        self.assertIn("/FB5-Space-Combat-Sim-1.2.3-windows-x86_64-setup", args)
        self.assertTrue(args[-1].endswith("\\packaging\\windows\\installer.iss"), args[-1])

    @unittest.skipUnless((ICONS / "icon.ico").is_file() and (ICONS / "icon.png").is_file(), "needs the generated icon")
    def test_a_file_too_large_for_a_release_fails(self) -> None:
        result = self.build(2_000_000_000, *InstallerTests.EXPORT)
        self.assertEqual(result.returncode, 1)
        self.assertIn("2000000000", result.stderr)

    def test_a_download_with_another_hash_is_refused_and_not_kept(self) -> None:
        source, target = self.tmp / "source", self.tmp / "target"
        source.write_bytes(b"not the pinned file")
        call = f'source scripts/lib_release.sh; fetch_pinned "{source.as_uri()}" {"0" * 64} "{target}"'
        result = subprocess.run([BASH, "-c", call], cwd=ROOT, capture_output=True, text=True, check=False)
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("SHA-256", result.stderr)
        self.assertEqual(sorted(os.listdir(self.tmp)), ["source"])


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


class IconTests(unittest.TestCase):
    """Without these the game's window shows Godot's icon: the engine falls back to it and says nothing."""

    FOLDER = "assets/generated/app_icon/"

    def test_the_running_game_names_its_icon(self) -> None:
        lines = (ROOT / "project.godot").read_text(encoding="utf-8").splitlines()
        self.assertIn(f'config/icon="res://{self.FOLDER}icon.png"', lines)
        self.assertIn(f'config/windows_native_icon="res://{self.FOLDER}icon.ico"', lines)

    def test_no_preset_leaves_the_icon_out(self) -> None:
        for name in ("Linux release", "Windows release", "macOS release"):
            self.assertNotIn("app_icon", preset(name)["exclude_filter"], name)
        # Godot packs config/icon by itself, but not the .ico the window asks for on Windows.
        self.assertIn(f"{self.FOLDER}icon.ico", preset("Windows release")["include_filter"].split(","))

    def test_the_windows_exes_carry_it(self) -> None:
        windows = preset("Windows release")
        for key in ("application/icon", "application/console_wrapper_icon"):
            self.assertEqual(windows[key], f"res://{self.FOLDER}icon.ico")

    def test_an_export_without_the_icon_stops(self) -> None:
        script = (ROOT / "scripts" / "build_release.sh").read_text(encoding="utf-8")
        self.assertIn("for f in icon.ico icon.png; do", script)


class MacPresetTests(unittest.TestCase):
    def test_the_mac_preset_is_arm64_and_leaves_signing_to_the_script(self) -> None:
        mac = preset("macOS release")
        self.assertEqual(mac["platform"], "macOS")
        self.assertEqual(mac["binary_format/architecture"], "arm64")
        self.assertEqual(mac["codesign/codesign"], "0")
        self.assertEqual(mac["notarization/notarization"], "0")
        self.assertEqual(mac["export_path"], "build/macos/B5 Space Combat Sim.app")
        self.assertEqual(mac["application/icon"], "res://assets/generated/app_icon/icon.png")

    def test_the_app_claims_only_a_macos_that_runs_its_baked_shaders(self) -> None:
        """The version is also what the shaders are baked for: below 14 the largest do not load and print errors. It may never go
        below 13, which Godot's own Apple Silicon build needs."""
        mac = preset("macOS release")
        self.assertEqual(mac["shader_baker/enabled"], "true")
        self.assertEqual(mac["application/min_macos_version_arm64"], "14.00")

    def test_it_shares_the_windows_filters_and_copyright(self) -> None:
        mac, windows = preset("macOS release"), preset("Windows release")
        for key in ("export_filter", "include_filter", "exclude_filter", "application/copyright", "script_export_mode"):
            # Windows alone reads an .ico for its window.
            self.assertEqual(mac[key], windows[key].replace(",assets/generated/app_icon/icon.ico", ""), key)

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


class NativeBuildStampTests(unittest.TestCase):
    """build_native.sh rebuilds when native/ changed and also when the engine did (api-custom makes the bindings from it):
    then it cleans godot-bindings first. The Windows cross-build is Linux only and refuses until setup_xwin.sh has run with
    its license flag. Runs a copy of the script in a scratch project with a stand-in cargo and engine, so nothing is built;
    on every OS (Git Bash on Windows)."""

    SCRIPTS = ("build_native.sh", "native_lib_name.sh", "lib_platform.sh", "xwin_env.sh", "setup_xwin.sh")
    LINUX = sys.platform.startswith("linux")

    def setUp(self) -> None:
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.root = Path(tmp.name)
        (self.root / "scripts").mkdir()
        for name in self.SCRIPTS:
            shutil.copy2(ROOT / "scripts" / name, self.root / "scripts" / name)
        (self.root / "native" / "src").mkdir(parents=True)
        self.source = self.root / "native" / "src" / "lib.rs"
        self.source.write_text("// lib\n")
        os.utime(self.source, (1_000_000, 1_000_000))
        self.lib = self.bash_out(f'source "{self.posix(self.root / "scripts" / "native_lib_name.sh")}"; native_lib_name')
        fake = self.root / "fakebin"
        fake.mkdir()
        # The stand-in cargo "builds" by writing the library where cargo would and logs each call; the stand-in engine prints
        # the version in its version file.
        (fake / "cargo").write_text(
            '#!/bin/sh\nmkdir -p "$CARGO_TARGET_DIR/release"\necho "$*" >> "$CARGO_TARGET_DIR/cargo_calls"\n'
            f'[ "$1" = clean ] && exit 0\necho lib > "$CARGO_TARGET_DIR/release/{self.lib}"\n'
        )
        (fake / "rustup").write_text("#!/bin/sh\nexit 0\n")
        self.engine = self.root / "engine" / "godot"
        self.engine.parent.mkdir()
        self.engine.write_text(f'#!/bin/sh\ncat "{self.posix(self.root / "engine" / "version")}"\n')
        self.set_version("4.8.stable")
        for tool in (fake / "cargo", fake / "rustup", self.engine):
            tool.chmod(0o755)
        self.env = {
            **os.environ,
            "PATH": self.posix(fake) + ":" + self.bash_out('echo "$PATH"'),
            "CARGO_TARGET_DIR": str(self.root / "target"),
            "GODOT4_BIN": str(self.engine),
        }

    def posix(self, path: Path) -> str:
        """The path as bash spells it (Git Bash: /c/...)."""
        if os.name != "nt":
            return str(path)
        return self.bash_out(f"cygpath -u '{path}'")

    @staticmethod
    def bash_out(command: str) -> str:
        return subprocess.run([BASH, "-c", command], capture_output=True, text=True, check=True).stdout.strip()

    def set_version(self, version: str) -> None:
        (self.root / "engine" / "version").write_text(version + "\n")

    def native(self, *args: str, **env: str) -> subprocess.CompletedProcess:
        return subprocess.run(
            [BASH, self.posix(self.root / "scripts" / "build_native.sh"), *args],
            env={**self.env, **env}, capture_output=True, text=True, check=False,
        )

    def cargo_calls(self) -> list[str]:
        calls = self.root / "target" / "cargo_calls"
        return calls.read_text().splitlines() if calls.exists() else []

    def builds(self) -> int:
        return sum(1 for call in self.cargo_calls() if call.startswith("build"))

    def cleans(self) -> int:
        return sum(1 for call in self.cargo_calls() if call == "clean --release --locked -p godot-bindings")

    def test_a_missing_library_is_built_then_up_to_date(self) -> None:
        self.assertEqual(self.native("--check").returncode, 1)
        result = self.native()
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertTrue((self.root / "bin" / self.lib).is_file())
        self.assertEqual(self.native("--check").returncode, 0)
        self.assertIn("up to date", self.native().stdout)
        self.assertEqual((self.builds(), self.cleans()), (1, 1))

    def test_an_engine_bump_alone_rebuilds_the_bindings(self) -> None:
        self.assertEqual(self.native().returncode, 0)
        self.set_version("4.8.1.stable")
        self.assertEqual(self.native("--check").returncode, 1)
        self.assertEqual(self.native().returncode, 0)
        self.assertEqual(self.native("--check").returncode, 0)
        self.assertEqual((self.builds(), self.cleans()), (2, 2))

    def test_another_engine_binary_rebuilds(self) -> None:
        self.assertEqual(self.native().returncode, 0)
        other = self.root / "engine" / "godot-b"
        shutil.copy2(self.engine, other)
        self.assertEqual(self.native("--check", GODOT4_BIN=str(other)).returncode, 1)

    def test_a_link_to_the_engine_counts_as_the_engine(self) -> None:
        if os.name == "nt":
            self.skipTest("symbolic links need extra rights on Windows")
        link = self.root / "godot-link"
        link.symlink_to(self.engine)
        self.assertEqual(self.native().returncode, 0)
        self.assertEqual(self.native("--check", GODOT4_BIN=str(link)).returncode, 0)

    def test_an_engine_that_prints_no_version_stops_the_build(self) -> None:
        self.set_version("")
        result = self.native()
        self.assertEqual(result.returncode, 1)
        self.assertIn("printed no --version", result.stderr)
        self.assertEqual(self.native("--check").returncode, 1)
        missing = self.native(GODOT4_BIN=str(self.root / "engine" / "none"))
        self.assertEqual(missing.returncode, 1)
        self.assertIn("no engine at", missing.stderr)
        self.assertEqual(self.cargo_calls(), [])

    def test_a_changed_source_rebuilds(self) -> None:
        self.assertEqual(self.native().returncode, 0)
        # Older than the library, as a checkout copied with its file times may be: the content decides.
        self.source.write_text("// changed\n")
        os.utime(self.source, (1_000_000, 1_000_000))
        self.assertEqual(self.native("--check").returncode, 1)
        self.assertEqual(self.native().returncode, 0)
        self.assertEqual(self.native("--check").returncode, 0)
        self.assertEqual((self.builds(), self.cleans()), (2, 1))
        self.assertEqual(self.cargo_calls().count("clean --release --locked -p scs_native"), 2)

    def test_touched_sources_alone_do_not_rebuild(self) -> None:
        self.assertEqual(self.native().returncode, 0)
        os.utime(self.source, (4_000_000_000, 4_000_000_000))
        self.assertEqual(self.native("--check").returncode, 0)

    def test_a_removed_source_rebuilds(self) -> None:
        extra = self.source.with_name("extra.rs")
        extra.write_text("// extra\n")
        self.assertEqual(self.native().returncode, 0)
        extra.unlink()
        self.assertEqual(self.native("--check").returncode, 1)

    def test_a_library_from_elsewhere_is_replaced(self) -> None:
        self.assertEqual(self.native().returncode, 0)
        library = self.root / "bin" / self.lib
        library.write_text("another checkout's\n")
        self.assertEqual(self.native("--check").returncode, 1)
        self.assertEqual(self.native().returncode, 0)
        self.assertEqual(library.read_text(), "lib\n")

    def test_the_windows_build_is_linux_only_and_checks_its_own_library(self) -> None:
        self.assertEqual(self.native().returncode, 0)
        self.assertEqual(self.native("--check", "--target", "windows").returncode, 1 if self.LINUX else 2)
        self.assertEqual(self.native("--target", "linux").returncode, 2)

    def test_the_windows_build_needs_the_license_flag_first(self) -> None:
        result = self.native("--target", "windows")
        if self.LINUX:
            self.assertEqual(result.returncode, 1)
            self.assertIn("setup_xwin.sh --accept-license", result.stderr)
        else:
            self.assertEqual(result.returncode, 2)
        self.assertEqual(self.cargo_calls(), [])
        setup = subprocess.run(
            [BASH, self.posix(self.root / "scripts" / "setup_xwin.sh")], env=self.env, capture_output=True, text=True,
            check=False,
        )
        self.assertEqual(setup.returncode, 2)
        self.assertIn("go.microsoft.com", setup.stderr)
        self.assertFalse((self.root / ".tools" / "xwin").exists())


class BuildCommitTests(unittest.TestCase):
    """The local Windows zip records the commit it was built from and whether the working tree was dirty
    (build_release.sh --windows); proton_smoke.sh --local refuses anything but HEAD's clean build unless --any-commit.
    Runs the two scripts' copies in a scratch git repository."""

    def setUp(self) -> None:
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.repo = Path(tmp.name)
        (self.repo / "scripts").mkdir()
        for name in ("lib_release.sh", "proton_smoke.sh"):
            shutil.copy2(ROOT / "scripts" / name, self.repo / "scripts" / name)
        (self.repo / "file.txt").write_text("one\n")
        (self.repo / ".gitignore").write_text("game.zip*\ntmp/\n")
        self.git("init", "-q")
        self.git("add", ".")
        self.git("-c", "user.name=t", "-c", "user.email=t@example.invalid", "commit", "-q", "-m", "one")
        self.zip = self.repo / "game.zip"
        self.zip.write_bytes(b"zip")

    def git(self, *args: str) -> str:
        return subprocess.run(["git", "-C", str(self.repo), *args], capture_output=True, text=True, check=True).stdout.strip()

    def lib(self, call: str, before: str = "") -> str:
        """Runs a lib_release.sh call on the zip's commit file; `before` runs first, inside the same shell."""
        script = f'source scripts/lib_release.sh; {before} {call} . game.zip.commit'
        return subprocess.run([BASH, "-c", script], cwd=self.repo, capture_output=True, text=True, check=True).stdout

    def smoke(self, *args: str) -> subprocess.CompletedProcess:
        return subprocess.run(
            [BASH, "scripts/proton_smoke.sh", "--local", "game.zip", *args],
            cwd=self.repo, env={**os.environ, "TMPDIR": str(self.repo / "tmp")}, capture_output=True, text=True, check=False,
        )

    def test_a_clean_build_of_head_passes(self) -> None:
        self.lib("build_commit_write")
        self.assertEqual((self.repo / "game.zip.commit").read_text().split(), [self.git("rev-parse", "HEAD"), "clean"])
        self.assertEqual(self.lib("build_commit_problem"), "")
        result = self.smoke("--check-commit")
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn(self.git("rev-parse", "HEAD")[:8], result.stdout)

    def test_a_dirty_build_is_refused_unless_any_commit(self) -> None:
        (self.repo / "file.txt").write_text("two\n")
        self.lib("build_commit_write")
        self.assertEqual((self.repo / "game.zip.commit").read_text().split()[1], "dirty")
        self.assertIn("dirty working tree", self.lib("build_commit_problem"))
        result = self.smoke("--check-commit")
        self.assertEqual(result.returncode, 1)
        self.assertIn("dirty working tree", result.stderr)
        self.assertIn("--any-commit", result.stderr)

    def test_an_untracked_file_makes_the_build_dirty(self) -> None:
        (self.repo / "new.txt").write_text("new\n")
        self.lib("build_commit_write")
        self.assertIn("dirty working tree", self.lib("build_commit_problem"))

    def test_a_tree_dirty_at_the_start_or_head_moved_during_the_build_is_dirty(self) -> None:
        dirty_then = '(echo two > file.txt; s="$(build_tree_state .)"; git checkout -q -- file.txt; build_commit_write . game.zip.commit "$s")'
        self.lib("true", dirty_then + ";")
        self.assertEqual((self.repo / "game.zip.commit").read_text().split()[1], "dirty")
        self.lib("build_commit_write", 's="$(build_tree_state .)"; build_commit_write . game.zip.commit "$s";')
        self.assertEqual(self.lib("build_commit_problem"), "")
        self.lib("true", 's="0000000000000000000000000000000000000000 clean"; build_commit_write . game.zip.commit "$s";')
        self.assertEqual((self.repo / "game.zip.commit").read_text().split()[1], "dirty")

    def test_a_one_line_commit_file_predates_the_check(self) -> None:
        (self.repo / "game.zip.commit").write_text(self.git("rev-parse", "HEAD") + "\r\n")
        self.assertIn("predates the commit check", self.lib("build_commit_problem"))

    def test_windows_line_ends_are_read(self) -> None:
        (self.repo / "game.zip.commit").write_text(self.git("rev-parse", "HEAD") + "\r\nclean\r\n")
        self.assertEqual(self.lib("build_commit_problem"), "")

    def test_a_build_of_another_commit_is_refused(self) -> None:
        self.lib("build_commit_write")
        (self.repo / "file.txt").write_text("two\n")
        self.git("-c", "user.name=t", "-c", "user.email=t@example.invalid", "commit", "-q", "-am", "two")
        self.assertIn("not HEAD", self.lib("build_commit_problem"))
        self.assertEqual(self.smoke("--check-commit").returncode, 1)

    def test_a_zip_without_its_commit_file_is_refused(self) -> None:
        result = self.smoke("--check-commit")
        self.assertEqual(result.returncode, 1)
        self.assertIn("game.zip.commit", result.stderr)

    def test_any_commit_and_check_commit_need_a_local_zip_and_exclude_each_other(self) -> None:
        self.assertEqual(self.smoke("--any-commit", "--check-commit").returncode, 2)
        alone = subprocess.run([BASH, "scripts/proton_smoke.sh", "--check-commit"], cwd=self.repo, capture_output=True,
                               text=True, check=False)
        self.assertEqual(alone.returncode, 2)

if __name__ == "__main__":
    unittest.main()
