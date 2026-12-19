#!/usr/bin/env python3
"""Render a local OpenSSH config snippet from a Jinja2 template.

Designed for Terraform's ``external`` data source (reads JSON from stdin and
writes ``{"content": "..."}`` to stdout) so SSH config formatting stays out of
HCL and can be customized freely via ``templates/ssh-config.conf.j2``.
"""

import json
import sys
from pathlib import Path


def fail(message: str) -> None:
    sys.stderr.write(f"render-ssh-config.py: {message}\n")
    sys.exit(1)


def render_ssh_config(
    template_path: str | Path,
    hosts: list[dict],
    *,
    default_user: str = "",
    identity_file: str = "",
    strict_host_key_checking: str = "no",
) -> str:
    """Render an SSH config snippet from a Jinja2 template."""
    try:
        from jinja2 import Environment, FileSystemLoader, StrictUndefined
    except ImportError:
        fail(
            "The 'jinja2' Python package is required to render the SSH config template "
            "(install via your OS package manager or pip: python3-jinja2 / jinja2)."
        )

    tpl_path = Path(template_path).expanduser().resolve()
    if not tpl_path.is_file():
        fail(f"SSH config template not found: {tpl_path}")

    normalized_hosts: list[dict] = []
    all_aliases: list[str] = []
    seen_aliases: set[str] = set()

    for host in hosts:
        ip = str(host.get("ip") or "").strip()
        if not ip:
            continue

        raw_aliases = host.get("aliases") or [ip]
        aliases: list[str] = []
        for alias in raw_aliases:
            cleaned = str(alias).strip()
            if cleaned and cleaned not in aliases:
                aliases.append(cleaned)
        if ip not in aliases:
            aliases.append(ip)

        for alias in aliases:
            if alias not in seen_aliases:
                seen_aliases.add(alias)
                all_aliases.append(alias)

        normalized_hosts.append(
            {
                "aliases": aliases,
                "ip": ip,
                "user": str(host.get("user") or "").strip(),
            }
        )

    env = Environment(
        loader=FileSystemLoader(str(tpl_path.parent)),
        autoescape=False,  # noqa: S701 - OpenSSH config text, not HTML
        trim_blocks=True,
        lstrip_blocks=True,
        keep_trailing_newline=True,
        undefined=StrictUndefined,
    )
    template = env.get_template(tpl_path.name)

    return template.render(
        hosts=normalized_hosts,
        all_aliases=all_aliases,
        default_user=default_user.strip(),
        identity_file=identity_file.strip(),
        strict_host_key_checking=strict_host_key_checking.strip() or "no",
    )


def main() -> None:
    try:
        query = json.load(sys.stdin)
    except json.JSONDecodeError as exc:
        fail(f"Invalid JSON input on stdin: {exc}")

    template_path = query.get("template", "")
    if not template_path:
        fail("Missing required query parameter: 'template'")

    hosts_raw = query.get("hosts_json", "[]")
    try:
        hosts = json.loads(hosts_raw) if isinstance(hosts_raw, str) else hosts_raw
    except json.JSONDecodeError as exc:
        fail(f"Invalid JSON in 'hosts_json': {exc}")

    if not isinstance(hosts, list):
        fail("'hosts_json' must decode to a JSON list")

    content = render_ssh_config(
        template_path=template_path,
        hosts=hosts,
        default_user=query.get("default_user", ""),
        identity_file=query.get("identity_file", ""),
        strict_host_key_checking=query.get("strict_host_key_checking", "no"),
    )

    json.dump({"content": content}, sys.stdout)


if __name__ == "__main__":
    main()
