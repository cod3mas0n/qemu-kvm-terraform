"""Unit tests for scripts/render-ssh-config.py and templates/ssh-config.conf.j2."""

import json
import subprocess
import sys
import unittest
from pathlib import Path

REPO_ROOT = Path(__file__).resolve().parent.parent
SCRIPT = REPO_ROOT / "scripts" / "render-ssh-config.py"
TEMPLATE = REPO_ROOT / "templates" / "ssh-config.conf.j2"


class RenderSSHConfigTests(unittest.TestCase):
    def _run_script(self, payload: dict) -> str:
        proc = subprocess.run(
            [sys.executable, str(SCRIPT)],
            input=json.dumps(payload),
            capture_output=True,
            text=True,
            check=True,
        )
        return json.loads(proc.stdout)["content"]

    def test_renders_compact_hosts_and_shared_block(self) -> None:
        content = self._run_script(
            {
                "template": str(TEMPLATE),
                "hosts_json": json.dumps(
                    [
                        {
                            "aliases": ["debian-13-1", "192.168.125.254"],
                            "ip": "192.168.125.254",
                            "user": "",
                        },
                        {
                            "aliases": ["rocky-10-1", "192.168.125.165"],
                            "ip": "192.168.125.165",
                            "user": "",
                        },
                    ]
                ),
                "default_user": "rick",
                "identity_file": "",
                "strict_host_key_checking": "no",
            }
        )

        self.assertIn(
            "Host debian-13-1 192.168.125.254\n    HostName 192.168.125.254\n",
            content,
        )
        self.assertIn(
            "Host rocky-10-1 192.168.125.165\n    HostName 192.168.125.165\n",
            content,
        )
        self.assertIn(
            "Host debian-13-1 192.168.125.254 rocky-10-1 192.168.125.165\n"
            "    StrictHostKeyChecking no\n"
            "    UserKnownHostsFile /dev/null\n"
            "    LogLevel ERROR\n"
            "    User rick\n"
            "    Port 22\n",
            content,
        )
        # Shared options should appear only once (in the shared block, not repeated per VM)
        self.assertEqual(content.count("StrictHostKeyChecking"), 1)
        self.assertEqual(content.count("UserKnownHostsFile"), 1)

    def test_per_vm_user_and_accept_new(self) -> None:
        content = self._run_script(
            {
                "template": str(TEMPLATE),
                "hosts_json": json.dumps(
                    [
                        {
                            "aliases": ["debian-13-1", "192.168.125.10"],
                            "ip": "192.168.125.10",
                            "user": "debian",
                        }
                    ]
                ),
                "default_user": "rick",
                "identity_file": "/home/robot/.ssh/id_ed25519",
                "strict_host_key_checking": "accept-new",
            }
        )

        self.assertIn(
            "Host debian-13-1 192.168.125.10\n    HostName 192.168.125.10\n    User debian\n",
            content,
        )
        self.assertIn("    IdentityFile /home/robot/.ssh/id_ed25519\n", content)
        self.assertIn("    StrictHostKeyChecking accept-new\n", content)
        self.assertNotIn("UserKnownHostsFile", content)

    def test_empty_hosts_omits_shared_block(self) -> None:
        content = self._run_script(
            {
                "template": str(TEMPLATE),
                "hosts_json": "[]",
                "default_user": "",
                "identity_file": "",
                "strict_host_key_checking": "no",
            }
        )

        self.assertIn("Include config.d/*.conf", content)
        self.assertNotIn("\nHost ", content)


if __name__ == "__main__":
    unittest.main()
