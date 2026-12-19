"""Unit tests for scripts/changelog.py."""

import shutil
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

REPO_ROOT = Path(__file__).resolve().parent.parent
SCRIPT = REPO_ROOT / "scripts" / "changelog.py"

SAMPLE_PROVIDER_TF = """terraform {
  required_providers {
    libvirt = {
      source  = "dmacvicar/libvirt"
      version = "0.9.9"
    }
  }
}
"""

SAMPLE_CHANGELOG = """<!-- markdownlint-disable-file MD024 -->
# Changelog

## [Unreleased]

### Added

- Added configurable network CIDR and DHCP range.

### Fixed

- Fixed dynamic-inventory read-only libvirt error.

## [libvirt-0.9.9-v0.1.0] - 2026-12-09

### Added

- Initial v0.9.9 release.

[Unreleased]: https://github.com/cod3mas0n/qemu-kvm-terraform/compare/libvirt-0.9.9-v0.1.0...HEAD
[libvirt-0.9.9-v0.1.0]: https://github.com/cod3mas0n/qemu-kvm-terraform/releases/tag/libvirt-0.9.9-v0.1.0
"""


class ChangelogScriptTests(unittest.TestCase):
    def _setup_workspace(self, tmp: str) -> tuple[Path, Path]:
        root = Path(tmp)
        changelog = root / "CHANGELOG.md"
        provider_tf = root / "provider.tf"
        changelog.write_text(SAMPLE_CHANGELOG, encoding="utf-8")
        provider_tf.write_text(SAMPLE_PROVIDER_TF, encoding="utf-8")
        return changelog, provider_tf

    def _run(
        self,
        changelog: Path,
        provider_tf: Path,
        *args: str,
        check: bool = True,
    ) -> subprocess.CompletedProcess:
        return subprocess.run(
            [
                sys.executable,
                str(SCRIPT),
                "--changelog",
                str(changelog),
                "--provider-tf",
                str(provider_tf),
                *args,
            ],
            capture_output=True,
            text=True,
            check=check,
        )

    def test_status_reports_provider_and_next_bumps(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            changelog, provider_tf = self._setup_workspace(tmp)
            proc = self._run(changelog, provider_tf, "status")
            self.assertIn("Provider version : 0.9.9", proc.stdout)
            self.assertIn("Latest release   : libvirt-0.9.9-v0.1.0 (2026-12-09)", proc.stdout)
            self.assertIn("--bump minor -> libvirt-0.9.9-v0.2.0", proc.stdout)
            self.assertIn("--bump patch -> libvirt-0.9.9-v0.1.1", proc.stdout)
            self.assertIn("--bump major -> libvirt-0.9.9-v1.0.0", proc.stdout)

    def test_add_existing_and_new_sections_in_order(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            changelog, provider_tf = self._setup_workspace(tmp)
            self._run(changelog, provider_tf, "add", "added", "Added new feature.")
            self._run(changelog, provider_tf, "add", "changed", "Changed default setting.")

            text = changelog.read_text(encoding="utf-8")
            self.assertIn("- Added new feature.", text)
            self.assertIn("### Changed\n\n- Changed default setting.", text)
            self.assertLess(text.index("### Added"), text.index("### Changed"))
            self.assertLess(text.index("### Changed"), text.index("### Fixed"))

    def test_release_bump_minor_updates_heading_and_links(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            changelog, provider_tf = self._setup_workspace(tmp)
            self._run(
                changelog,
                provider_tf,
                "release",
                "--bump",
                "minor",
                "--date",
                "2026-12-19",
            )

            text = changelog.read_text(encoding="utf-8")
            self.assertIn("## [Unreleased]\n\n## [libvirt-0.9.9-v0.2.0] - 2026-12-19", text)
            self.assertIn(
                "[Unreleased]: https://github.com/cod3mas0n/qemu-kvm-terraform/compare/"
                "libvirt-0.9.9-v0.2.0...HEAD",
                text,
            )
            self.assertIn(
                "[libvirt-0.9.9-v0.2.0]: https://github.com/cod3mas0n/qemu-kvm-terraform/compare/"
                "libvirt-0.9.9-v0.1.0...libvirt-0.9.9-v0.2.0",
                text,
            )

    def test_release_dry_run_does_not_modify_file(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            changelog, provider_tf = self._setup_workspace(tmp)
            proc = self._run(
                changelog,
                provider_tf,
                "release",
                "0.2.0",
                "--date",
                "2026-12-19",
                "--dry-run",
            )
            self.assertIn("## [libvirt-0.9.9-v0.2.0] - 2026-12-19", proc.stdout)
            self.assertEqual(changelog.read_text(encoding="utf-8"), SAMPLE_CHANGELOG)

    def test_set_date_updates_release_heading(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            changelog, provider_tf = self._setup_workspace(tmp)
            self._run(
                changelog,
                provider_tf,
                "set-date",
                "libvirt-0.9.9-v0.1.0",
                "--date",
                "2026-12-15",
            )
            text = changelog.read_text(encoding="utf-8")
            self.assertIn("## [libvirt-0.9.9-v0.1.0] - 2026-12-15", text)
            self.assertNotIn("2026-12-09", text)

    def test_release_commit_and_tag_in_git_repo(self) -> None:
        git_bin = shutil.which("git")
        if not git_bin:
            self.skipTest("git not available")

        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            changelog, provider_tf = self._setup_workspace(tmp)

            subprocess.run([git_bin, "-C", str(root), "init"], check=True, capture_output=True)
            subprocess.run(
                [git_bin, "-C", str(root), "config", "user.name", "Test User"],
                check=True,
                capture_output=True,
            )
            subprocess.run(
                [git_bin, "-C", str(root), "config", "user.email", "test@example.com"],
                check=True,
                capture_output=True,
            )
            subprocess.run(
                [git_bin, "-C", str(root), "config", "commit.gpgsign", "false"],
                check=True,
                capture_output=True,
            )
            subprocess.run(
                [git_bin, "-C", str(root), "config", "tag.gpgsign", "false"],
                check=True,
                capture_output=True,
            )
            subprocess.run(
                [git_bin, "-C", str(root), "add", "CHANGELOG.md", "provider.tf"],
                check=True,
                capture_output=True,
            )
            subprocess.run(
                [git_bin, "-C", str(root), "commit", "-m", "init"],
                check=True,
                capture_output=True,
            )

            self._run(
                changelog,
                provider_tf,
                "release",
                "--bump",
                "minor",
                "--date",
                "2026-12-19",
                "--commit",
                "--tag",
            )

            tags = subprocess.run(
                [git_bin, "-C", str(root), "tag", "-l"],
                check=True,
                capture_output=True,
                text=True,
            ).stdout.splitlines()
            self.assertEqual(tags, ["libvirt-0.9.9-v0.2.0"])

            tag_msg = subprocess.run(
                [git_bin, "-C", str(root), "tag", "-n99", "libvirt-0.9.9-v0.2.0"],
                check=True,
                capture_output=True,
                text=True,
            ).stdout
            self.assertIn("Release libvirt-0.9.9-v0.2.0", tag_msg)
            self.assertIn("Added configurable network CIDR and DHCP range.", tag_msg)


if __name__ == "__main__":
    unittest.main()
