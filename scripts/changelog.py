#!/usr/bin/env python3
"""Manage CHANGELOG.md entries, release dates, version bumps, and Git tags.

Follows Keep a Changelog 1.1.0 and this repository's tag convention:
``libvirt-<provider_version>-v<project_version>`` (for example,
``libvirt-0.9.9-v0.2.0``), auto-detecting the libvirt provider version
from ``provider.tf``.

Examples:
    ./scripts/changelog.py status
    ./scripts/changelog.py add fixed "Fix DHCP range for /28 subnets"
    ./scripts/changelog.py release --bump minor --dry-run
    ./scripts/changelog.py release 0.2.0 --commit --tag
    ./scripts/changelog.py set-date libvirt-0.9.9-v0.2.0 --date 2026-12-20
    ./scripts/changelog.py tag
"""

import argparse
import datetime as dt
import difflib
import re
import shutil
import subprocess
import sys
from pathlib import Path

REPO_ROOT = Path(__file__).resolve().parent.parent
DEFAULT_CHANGELOG = REPO_ROOT / "CHANGELOG.md"
DEFAULT_PROVIDER_TF = REPO_ROOT / "provider.tf"

SECTIONS_ORDER = [
    "Added",
    "Changed",
    "Deprecated",
    "Removed",
    "Fixed",
    "Security",
]
SECTION_MAP = {name.lower(): name for name in SECTIONS_ORDER}

UNRELEASED_RE = re.compile(r"^## \[Unreleased\][ \t]*$", re.MULTILINE)
RELEASE_HEADING_RE = re.compile(
    r"^## \[(?P<tag>[^\]]+)\] - (?P<date>\d{4}-\d{2}-\d{2})[ \t]*$",
    re.MULTILINE,
)
REF_LINK_RE = re.compile(r"^\[(?P<label>[^\]]+)\]:[ \t]*(?P<url>\S+)[ \t]*$", re.MULTILINE)
TAG_SEMVER_RE = re.compile(
    r"^(?:libvirt-(?P<provider>\d+\.\d+\.\d+)-)?v?(?P<major>\d+)\.(?P<minor>\d+)\.(?P<patch>\d+)$"
)
PROVIDER_VERSION_RE = re.compile(
    r'libvirt\s*=\s*\{[^}]*?version\s*=\s*"([^"]+)"',
    re.DOTALL,
)


def fail(message: str) -> None:
    sys.stderr.write(f"changelog.py: {message}\n")
    sys.exit(1)


def parse_iso_date(value: str | None) -> str:
    if not value:
        return dt.date.today().isoformat()
    try:
        parsed = dt.date.fromisoformat(value)
    except ValueError as exc:
        fail(f"Invalid date '{value}' (expected YYYY-MM-DD): {exc}")
    return parsed.isoformat()


def detect_provider_version(provider_tf: Path) -> str:
    if not provider_tf.is_file():
        fail(f"Provider file not found: {provider_tf}")
    text = provider_tf.read_text(encoding="utf-8")
    match = PROVIDER_VERSION_RE.search(text)
    if not match:
        fail(f"Could not detect libvirt provider version from {provider_tf}")
    version_raw = match.group(1)
    semver = re.search(r"(\d+\.\d+\.\d+)", version_raw)
    if not semver:
        fail(f"Could not parse semantic version from libvirt constraint: {version_raw!r}")
    return semver.group(1)


def detect_repo_url(changelog_text: str, repo_root: Path) -> str | None:
    for match in REF_LINK_RE.finditer(changelog_text):
        url = match.group("url")
        base_match = re.match(r"^(https?://[^/]+/[^/]+/[^/]+)/(?:compare|releases)/", url)
        if base_match:
            return base_match.group(1)

    git_bin = shutil.which("git")
    if not git_bin:
        return None
    proc = subprocess.run(
        [git_bin, "-C", str(repo_root), "remote", "get-url", "origin"],
        capture_output=True,
        text=True,
        check=False,
    )
    if proc.returncode != 0:
        return None
    remote = proc.stdout.strip()
    ssh_match = re.match(r"^git@([^:]+):(.+?)(?:\.git)?$", remote)
    if ssh_match:
        return f"https://{ssh_match.group(1)}/{ssh_match.group(2)}"
    https_match = re.match(r"^(https?://.+?)(?:\.git)?$", remote)
    if https_match:
        return https_match.group(1)
    return None


def list_releases(changelog_text: str) -> list[tuple[str, str]]:
    """Return ``[(tag, date), ...]`` in order from newest to oldest."""
    return [(m.group("tag"), m.group("date")) for m in RELEASE_HEADING_RE.finditer(changelog_text)]


def resolve_tag(
    version: str | None,
    bump: str | None,
    provider_version: str,
    releases: list[tuple[str, str]],
) -> str:
    if version and bump:
        fail("Specify either an explicit version or --bump, not both.")
    if not version and not bump:
        fail("Provide a version (e.g. 0.2.0 or libvirt-0.9.9-v0.2.0) or --bump patch|minor|major.")

    if version:
        if version.startswith("libvirt-"):
            if not TAG_SEMVER_RE.match(version):
                fail(
                    f"Invalid tag '{version}' "
                    "(expected libvirt-<provider_version>-v<major>.<minor>.<patch>)."
                )
            return version
        cleaned = version.lstrip("v")
        if not re.match(r"^\d+\.\d+\.\d+$", cleaned):
            fail(f"Invalid version '{version}' (expected X.Y.Z, vX.Y.Z, or full tag).")
        return f"libvirt-{provider_version}-v{cleaned}"

    major, minor, patch = 0, 0, 0
    if releases:
        latest_match = TAG_SEMVER_RE.match(releases[0][0])
        if latest_match:
            major = int(latest_match.group("major"))
            minor = int(latest_match.group("minor"))
            patch = int(latest_match.group("patch"))

    if bump == "major":
        major, minor, patch = major + 1, 0, 0
    elif bump == "minor":
        minor, patch = minor + 1, 0
    elif bump == "patch":
        patch += 1
    else:
        fail(f"Unsupported bump level: {bump}")

    return f"libvirt-{provider_version}-v{major}.{minor}.{patch}"


def split_ref_links(text: str) -> tuple[str, list[tuple[str, str]]]:
    """Separate body markdown from trailing reference-link definitions."""
    lines = text.splitlines()
    end_idx = len(lines)
    while end_idx > 0 and lines[end_idx - 1].strip() == "":
        end_idx -= 1

    link_start = end_idx
    while link_start > 0 and REF_LINK_RE.match(lines[link_start - 1]):
        link_start -= 1

    links: list[tuple[str, str]] = []
    for line in lines[link_start:end_idx]:
        match = REF_LINK_RE.match(line)
        if match:
            links.append((match.group("label"), match.group("url")))

    body = "\n".join(lines[:link_start]).rstrip() + "\n"
    return body, links


def join_with_ref_links(body: str, links: list[tuple[str, str]]) -> str:
    body_clean = body.rstrip() + "\n"
    if not links:
        return body_clean
    link_block = "\n".join(f"[{label}]: {url}" for label, url in links)
    return f"{body_clean}\n{link_block}\n"


def add_unreleased_entry(changelog_text: str, section_key: str, entry: str) -> str:
    section = SECTION_MAP.get(section_key.lower())
    if not section:
        valid = ", ".join(SECTIONS_ORDER)
        fail(f"Unknown section '{section_key}' (valid: {valid}).")

    bullet = entry.strip()
    if not bullet:
        fail("Changelog entry message cannot be empty.")
    if not bullet.startswith("- "):
        bullet = f"- {bullet}"

    body, links = split_ref_links(changelog_text)
    unreleased_match = UNRELEASED_RE.search(body)
    if not unreleased_match:
        first_release = RELEASE_HEADING_RE.search(body)
        insert_pos = first_release.start() if first_release else len(body)
        unreleased_block = f"## [Unreleased]\n\n### {section}\n\n{bullet}\n\n"
        updated_body = body[:insert_pos].rstrip() + "\n\n" + unreleased_block + body[insert_pos:]
        return join_with_ref_links(updated_body, links)

    section_start = unreleased_match.end()
    next_h2 = re.search(r"^## \[", body[section_start:], re.MULTILINE)
    section_end = section_start + next_h2.start() if next_h2 else len(body)
    unreleased_content = body[section_start:section_end]

    sec_re = re.compile(rf"^### {re.escape(section)}[ \t]*$", re.MULTILINE)
    sec_match = sec_re.search(unreleased_content)

    if sec_match:
        after_sec = sec_match.end()
        next_h3 = re.search(r"^### ", unreleased_content[after_sec:], re.MULTILINE)
        insert_at = after_sec + next_h3.start() if next_h3 else len(unreleased_content)
        before_part = unreleased_content[:insert_at].rstrip()
        after_part = unreleased_content[insert_at:].lstrip("\n")
        if after_part:
            new_unreleased = f"{before_part}\n{bullet}\n\n{after_part}"
        else:
            new_unreleased = f"{before_part}\n{bullet}\n\n"
    else:
        target_order = SECTIONS_ORDER.index(section)
        insert_pos = len(unreleased_content)
        for h3_match in re.finditer(r"^### (?P<name>[^\n]+)$", unreleased_content, re.MULTILINE):
            h3_name = h3_match.group("name").strip()
            if h3_name in SECTIONS_ORDER and SECTIONS_ORDER.index(h3_name) > target_order:
                insert_pos = h3_match.start()
                break

        before_part = unreleased_content[:insert_pos].strip("\n")
        after_part = unreleased_content[insert_pos:].lstrip("\n")
        pieces = []
        if before_part:
            pieces.append(before_part)
        pieces.append(f"### {section}\n\n{bullet}")
        if after_part:
            pieces.append(after_part.rstrip("\n"))
        new_unreleased = "\n\n" + "\n\n".join(pieces) + "\n\n"

    updated_body = body[:section_start] + new_unreleased + body[section_end:]
    return join_with_ref_links(updated_body, links)


def cut_release(
    changelog_text: str,
    tag: str,
    release_date: str,
    repo_url: str | None,
    *,
    allow_empty: bool = False,
) -> str:
    releases = list_releases(changelog_text)
    existing_tags = {rel_tag for rel_tag, _ in releases}
    if tag in existing_tags:
        fail(f"Release '{tag}' already exists in CHANGELOG.md.")

    body, links = split_ref_links(changelog_text)
    unreleased_match = UNRELEASED_RE.search(body)
    if not unreleased_match:
        fail("Could not find '## [Unreleased]' heading in CHANGELOG.md.")

    section_start = unreleased_match.end()
    next_h2 = re.search(r"^## \[", body[section_start:], re.MULTILINE)
    section_end = section_start + next_h2.start() if next_h2 else len(body)
    unreleased_content = body[section_start:section_end].strip()

    if not unreleased_content and not allow_empty:
        fail("No entries found under '## [Unreleased]' (pass --allow-empty to release anyway).")

    if unreleased_content:
        release_block = f"\n\n## [{tag}] - {release_date}\n\n{unreleased_content}\n\n"
    else:
        release_block = f"\n\n## [{tag}] - {release_date}\n\n"

    updated_body = body[:section_start] + release_block + body[section_end:].lstrip("\n")

    if repo_url:
        prev_tag = releases[0][0] if releases else None
        new_links: list[tuple[str, str]] = [("Unreleased", f"{repo_url}/compare/{tag}...HEAD")]
        if prev_tag:
            new_links.append((tag, f"{repo_url}/compare/{prev_tag}...{tag}"))
        else:
            new_links.append((tag, f"{repo_url}/releases/tag/{tag}"))
        for label, url in links:
            if label not in {"Unreleased", tag}:
                new_links.append((label, url))
        links = new_links

    return join_with_ref_links(updated_body, links)


def update_release_date(changelog_text: str, tag: str, new_date: str) -> str:
    pattern = re.compile(
        rf"^(## \[{re.escape(tag)}\] - )(\d{{4}}-\d{{2}}-\d{{2}})([ \t]*)$",
        re.MULTILINE,
    )
    updated, count = pattern.subn(rf"\g<1>{new_date}\g<3>", changelog_text, count=1)
    if count == 0:
        fail(f"Release heading '## [{tag}] - YYYY-MM-DD' not found in CHANGELOG.md.")
    return updated


def extract_release_notes(changelog_text: str, tag: str) -> str:
    body, _ = split_ref_links(changelog_text)
    pattern = re.compile(
        rf"^## \[{re.escape(tag)}\] - \d{{4}}-\d{{2}}-\d{{2}}[ \t]*$",
        re.MULTILINE,
    )
    match = pattern.search(body)
    if not match:
        fail(f"Release '{tag}' not found in CHANGELOG.md.")
    start = match.end()
    next_h2 = re.search(r"^## \[", body[start:], re.MULTILINE)
    end = start + next_h2.start() if next_h2 else len(body)
    return body[start:end].strip()


def run_git(repo_root: Path, args: list[str], *, check: bool = True) -> subprocess.CompletedProcess:
    git_bin = shutil.which("git")
    if not git_bin:
        fail("'git' executable not found in PATH.")
    proc = subprocess.run(
        [git_bin, "-C", str(repo_root), *args],
        capture_output=True,
        text=True,
        check=False,
    )
    if check and proc.returncode != 0:
        err = proc.stderr.strip() or proc.stdout.strip() or f"exit code {proc.returncode}"
        fail(f"git {' '.join(args)} failed: {err}")
    return proc


def create_git_tag(
    repo_root: Path,
    tag: str,
    message: str,
    *,
    sign: bool = False,
    dry_run: bool = False,
) -> None:
    existing = run_git(repo_root, ["tag", "-l", tag]).stdout.strip()
    if existing:
        fail(f"Git tag '{tag}' already exists.")

    cmd = ["tag", "-s" if sign else "-a", tag, "-m", message]
    if dry_run:
        print(f"[dry-run] git {' '.join(cmd[:-1])} <release-notes>")
        return
    run_git(repo_root, cmd)
    print(f"Created git tag: {tag}")


def print_diff(old_text: str, new_text: str, path: Path) -> None:
    diff = difflib.unified_diff(
        old_text.splitlines(keepends=True),
        new_text.splitlines(keepends=True),
        fromfile=f"a/{path.name}",
        tofile=f"b/{path.name}",
    )
    sys.stdout.writelines(diff)


def cmd_status(args: argparse.Namespace) -> None:
    changelog_path = Path(args.changelog)
    provider_path = Path(args.provider_tf)
    text = changelog_path.read_text(encoding="utf-8")
    provider_ver = args.provider_version or detect_provider_version(provider_path)
    releases = list_releases(text)

    body, _ = split_ref_links(text)
    unreleased_match = UNRELEASED_RE.search(body)
    has_unreleased = False
    if unreleased_match:
        start = unreleased_match.end()
        next_h2 = re.search(r"^## \[", body[start:], re.MULTILINE)
        end = start + next_h2.start() if next_h2 else len(body)
        has_unreleased = bool(body[start:end].strip())

    print(f"Provider version : {provider_ver}")
    if releases:
        print(f"Latest release   : {releases[0][0]} ({releases[0][1]})")
    else:
        print("Latest release   : none")
    print(f"Unreleased items : {'yes' if has_unreleased else 'no'}")
    print("Next versions    :")
    for level in ("patch", "minor", "major"):
        nxt = resolve_tag(None, level, provider_ver, releases)
        print(f"  --bump {level:<5} -> {nxt}")


def cmd_add(args: argparse.Namespace) -> None:
    changelog_path = Path(args.changelog)
    old_text = changelog_path.read_text(encoding="utf-8")
    new_text = add_unreleased_entry(old_text, args.section, args.message)

    if args.dry_run:
        print_diff(old_text, new_text, changelog_path)
        return

    changelog_path.write_text(new_text, encoding="utf-8")
    print(f"Added entry under [Unreleased] -> {SECTION_MAP[args.section.lower()]}")


def cmd_release(args: argparse.Namespace) -> None:
    changelog_path = Path(args.changelog)
    provider_path = Path(args.provider_tf)
    repo_root = changelog_path.resolve().parent

    old_text = changelog_path.read_text(encoding="utf-8")
    provider_ver = args.provider_version or detect_provider_version(provider_path)
    releases = list_releases(old_text)
    tag = resolve_tag(args.version, args.bump, provider_ver, releases)
    release_date = parse_iso_date(args.date)
    repo_url = detect_repo_url(old_text, repo_root)

    new_text = cut_release(
        old_text,
        tag,
        release_date,
        repo_url,
        allow_empty=args.allow_empty,
    )

    if args.dry_run:
        print(f"[dry-run] Release {tag} ({release_date})")
        print_diff(old_text, new_text, changelog_path)
        if args.commit:
            print(
                f"[dry-run] git add {changelog_path.name} && git commit -m 'chore(release): {tag}'"
            )
        if args.tag:
            create_git_tag(repo_root, tag, f"Release {tag}", sign=args.sign_tag, dry_run=True)
        return

    changelog_path.write_text(new_text, encoding="utf-8")
    print(f"Updated {changelog_path.name}: {tag} ({release_date})")

    if args.commit:
        run_git(repo_root, ["add", str(changelog_path)])
        commit_cmd = ["commit", "-m", f"chore(release): {tag}"]
        if args.signoff:
            commit_cmd.append("-s")
        run_git(repo_root, commit_cmd)
        print(f"Committed release changelog for {tag}")

    if args.tag:
        notes = extract_release_notes(new_text, tag)
        tag_message = f"Release {tag}\n\n{notes}" if notes else f"Release {tag}"
        create_git_tag(repo_root, tag, tag_message, sign=args.sign_tag)


def cmd_set_date(args: argparse.Namespace) -> None:
    changelog_path = Path(args.changelog)
    old_text = changelog_path.read_text(encoding="utf-8")
    releases = list_releases(old_text)

    if args.tag:
        tag = args.tag
    elif releases:
        tag = releases[0][0]
    else:
        fail("No releases found in CHANGELOG.md.")

    new_date = parse_iso_date(args.date)
    new_text = update_release_date(old_text, tag, new_date)

    if args.dry_run:
        print_diff(old_text, new_text, changelog_path)
        return

    changelog_path.write_text(new_text, encoding="utf-8")
    print(f"Updated date for {tag} to {new_date}")


def cmd_tag(args: argparse.Namespace) -> None:
    changelog_path = Path(args.changelog)
    repo_root = changelog_path.resolve().parent
    text = changelog_path.read_text(encoding="utf-8")
    releases = list_releases(text)

    if args.tag:
        tag = args.tag
    elif releases:
        tag = releases[0][0]
    else:
        fail("No releases found in CHANGELOG.md.")

    notes = extract_release_notes(text, tag)
    message = f"Release {tag}\n\n{notes}" if notes else f"Release {tag}"
    create_git_tag(repo_root, tag, message, sign=args.sign_tag, dry_run=args.dry_run)


def build_parser() -> argparse.ArgumentParser:
    parser = argparse.ArgumentParser(
        description="Manage CHANGELOG.md releases, dates, and Git tags.",
    )
    parser.add_argument(
        "--changelog",
        default=str(DEFAULT_CHANGELOG),
        help="Path to CHANGELOG.md (default: repo root CHANGELOG.md)",
    )
    parser.add_argument(
        "--provider-tf",
        default=str(DEFAULT_PROVIDER_TF),
        help="Path to provider.tf for auto-detecting libvirt provider version",
    )
    parser.add_argument(
        "--provider-version",
        default=None,
        help="Override detected libvirt provider version (e.g. 0.9.9)",
    )

    sub = parser.add_subparsers(dest="command", required=True)

    p_status = sub.add_parser("status", help="Show latest release, provider version, and next tags")
    p_status.set_defaults(func=cmd_status)

    p_add = sub.add_parser("add", help="Add an entry under ## [Unreleased]")
    p_add.add_argument(
        "section",
        choices=list(SECTION_MAP.keys()),
        help="Keep a Changelog section",
    )
    p_add.add_argument("message", help="Bullet text describing the change")
    p_add.add_argument("--dry-run", action="store_true", help="Preview diff without writing")
    p_add.set_defaults(func=cmd_add)

    p_rel = sub.add_parser("release", help="Promote ## [Unreleased] to a dated release section")
    p_rel.add_argument(
        "version",
        nargs="?",
        default=None,
        help="Project version (0.2.0 / v0.2.0) or full tag (libvirt-0.9.9-v0.2.0)",
    )
    p_rel.add_argument(
        "--bump",
        choices=["patch", "minor", "major"],
        default=None,
        help="Auto-increment latest project version instead of passing an explicit version",
    )
    p_rel.add_argument("--date", default=None, help="Release date YYYY-MM-DD (default: today)")
    p_rel.add_argument("--allow-empty", action="store_true", help="Allow empty Unreleased section")
    p_rel.add_argument("--commit", action="store_true", help="Commit CHANGELOG.md after updating")
    p_rel.add_argument("--signoff", action="store_true", help="Add Signed-off-by trailer to commit")
    p_rel.add_argument("--tag", action="store_true", help="Create an annotated Git tag")
    p_rel.add_argument("--sign-tag", action="store_true", help="GPG/SSH-sign the Git tag (-s)")
    p_rel.add_argument("--dry-run", action="store_true", help="Preview changes without modifying")
    p_rel.set_defaults(func=cmd_release)

    p_date = sub.add_parser("set-date", help="Set or update the release date of a changelog entry")
    p_date.add_argument("tag", nargs="?", default=None, help="Release tag (default: latest)")
    p_date.add_argument("--date", default=None, help="New date YYYY-MM-DD (default: today)")
    p_date.add_argument("--dry-run", action="store_true", help="Preview diff without writing")
    p_date.set_defaults(func=cmd_set_date)

    p_tag = sub.add_parser("tag", help="Create a Git tag for an existing CHANGELOG.md release")
    p_tag.add_argument("tag", nargs="?", default=None, help="Release tag (default: latest)")
    p_tag.add_argument("--sign-tag", action="store_true", help="GPG/SSH-sign the Git tag (-s)")
    p_tag.add_argument("--dry-run", action="store_true", help="Preview without creating tag")
    p_tag.set_defaults(func=cmd_tag)

    return parser


def main() -> None:
    parser = build_parser()
    args = parser.parse_args()
    args.func(args)


if __name__ == "__main__":
    main()
