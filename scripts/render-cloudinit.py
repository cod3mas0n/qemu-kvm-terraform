#!/usr/bin/env python3
"""Render cloud-init user-data for Terraform external data source.

Automatically decrypts Ansible Vault-encrypted cloud-init YAML files in memory
(using vault_password_file or ANSIBLE_VAULT_PASSWORD_FILE) while also supporting
plaintext #cloud-config files seamlessly.
"""

import json
import os
import shutil
import subprocess
import sys
import tempfile


def fail(message: str) -> None:
    sys.stderr.write(f"render-cloudinit.py: {message}\n")
    sys.exit(1)


def read_cloud_init(file_path: str, vault_password_file: str) -> str:
    if not os.path.isfile(file_path):
        fail(f"Cloud-init template not found: {file_path}")

    with open(file_path, encoding="utf-8") as fh:
        raw = fh.read()

    if not raw.startswith("$ANSIBLE_VAULT;"):
        return raw

    ansible_vault = shutil.which("ansible-vault")
    if not ansible_vault:
        fail(
            f"{file_path} is encrypted with Ansible Vault, "
            "but 'ansible-vault' is not installed in PATH."
        )

    pw_file = vault_password_file or os.environ.get("ANSIBLE_VAULT_PASSWORD_FILE", "")
    cmd = [ansible_vault, "view"]
    if pw_file:
        if not os.path.isfile(pw_file):
            fail(
                f"{file_path} is encrypted with Ansible Vault, "
                f"but vault password file was not found at: {pw_file}"
            )
        cmd.extend(["--vault-password-file", pw_file])
    cmd.append(file_path)

    env = os.environ.copy()
    tmp_dir = os.path.join(tempfile.gettempdir(), f"ansible-tf-{os.getuid()}")
    env.setdefault("ANSIBLE_LOCAL_TEMP", tmp_dir)

    proc = subprocess.run(cmd, capture_output=True, text=True, env=env, check=False)
    if proc.returncode != 0:
        err = proc.stderr.strip() or f"exit code {proc.returncode}"
        fail(f"Failed to decrypt {file_path} via ansible-vault: {err}")

    return proc.stdout


def main() -> None:
    try:
        query = json.load(sys.stdin)
    except json.JSONDecodeError as exc:
        fail(f"Invalid JSON input on stdin: {exc}")

    file_path = query.get("file", "")
    vault_password_file = query.get("vault_password_file", "")
    hostname = query.get("hostname", "")

    content = read_cloud_init(file_path, vault_password_file)

    if hostname:
        content = content.replace("${hostname}", hostname)

    json.dump({"user_data": content}, sys.stdout)


if __name__ == "__main__":
    main()
