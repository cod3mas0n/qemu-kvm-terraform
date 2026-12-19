"""Unit tests for dynamic-inventory.py."""

import importlib.util
import sys
import types
import unittest
from pathlib import Path
from unittest import mock

REPO_ROOT = Path(__file__).resolve().parent.parent


def load_inventory_module():
    """Load dynamic-inventory.py with a lightweight stub libvirt module if needed."""
    fake_libvirt = types.ModuleType("libvirt")

    class FakeLibvirtError(Exception):
        pass

    fake_libvirt.libvirtError = FakeLibvirtError
    fake_libvirt.VIR_CONNECT_LIST_NETWORKS_ACTIVE = 2
    fake_libvirt.VIR_CONNECT_LIST_DOMAINS_ACTIVE = 1
    fake_libvirt.VIR_DOMAIN_INTERFACE_ADDRESSES_SRC_AGENT = 1
    fake_libvirt.VIR_IP_ADDR_TYPE_IPV4 = 0
    fake_libvirt.registerErrorHandler = mock.Mock()
    fake_libvirt.open = mock.Mock()
    fake_libvirt.openReadOnly = mock.Mock()

    with mock.patch.dict(sys.modules, {"libvirt": fake_libvirt}):
        spec = importlib.util.spec_from_file_location(
            "dynamic_inventory",
            REPO_ROOT / "dynamic-inventory.py",
        )
        if spec is None or spec.loader is None:
            msg = "Failed to load dynamic-inventory.py"
            raise RuntimeError(msg)
        module = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(module)
        return module, fake_libvirt


class DynamicInventoryTests(unittest.TestCase):
    def test_uses_rw_connection_and_sets_ssh_common_args(self) -> None:
        mod, fake_libvirt = load_inventory_module()

        domain = mock.Mock()
        domain.name.return_value = "debian-13-1"
        domain.interfaceAddresses.return_value = {
            "ens3": {
                "addrs": [
                    {"type": fake_libvirt.VIR_IP_ADDR_TYPE_IPV4, "addr": "192.168.125.42"},
                ]
            }
        }

        conn = mock.Mock()
        conn.listAllNetworks.return_value = []
        conn.listAllDomains.return_value = [domain]
        fake_libvirt.open.return_value = conn

        inv = mod.get_vm_inventory("qemu:///system")

        fake_libvirt.registerErrorHandler.assert_called_once()
        fake_libvirt.open.assert_called_once_with("qemu:///system")
        fake_libvirt.openReadOnly.assert_not_called()
        domain.interfaceAddresses.assert_called_once()
        self.assertEqual(inv["terraform-hosts"]["hosts"], ["debian-13-1"])
        self.assertEqual(
            inv["terraform-hosts"]["vars"]["ansible_ssh_common_args"],
            mod.DEFAULT_SSH_COMMON_ARGS,
        )
        self.assertEqual(
            inv["_meta"]["hostvars"]["debian-13-1"], {"ansible_host": "192.168.125.42"}
        )

    def test_readonly_fallback_skips_agent_query_and_uses_dhcp(self) -> None:
        mod, fake_libvirt = load_inventory_module()

        domain = mock.Mock()
        domain.name.return_value = "debian-13-1"
        domain.XMLDesc.return_value = (
            "<domain><devices><interface>"
            "<mac address='52:54:00:11:22:33'/>"
            "</interface></devices></domain>"
        )

        network = mock.Mock()
        network.name.return_value = "terraform-network"
        network.DHCPLeases.return_value = [
            {
                "ipaddr": "192.168.125.99",
                "mac": "52:54:00:11:22:33",
                "hostname": "debian-13-1",
            }
        ]

        ro_conn = mock.Mock()
        ro_conn.listAllNetworks.return_value = [network]
        ro_conn.listAllDomains.return_value = [domain]

        fake_libvirt.open.side_effect = fake_libvirt.libvirtError("permission denied")
        fake_libvirt.openReadOnly.return_value = ro_conn

        inv = mod.get_vm_inventory("qemu:///system")

        fake_libvirt.openReadOnly.assert_called_once_with("qemu:///system")
        domain.interfaceAddresses.assert_not_called()
        self.assertEqual(inv["terraform-hosts"]["hosts"], ["debian-13-1"])
        self.assertEqual(
            inv["_meta"]["hostvars"]["debian-13-1"], {"ansible_host": "192.168.125.99"}
        )

    def test_strict_host_key_checking_omits_ssh_common_args(self) -> None:
        mod, fake_libvirt = load_inventory_module()

        conn = mock.Mock()
        conn.listAllNetworks.return_value = []
        conn.listAllDomains.return_value = []
        fake_libvirt.open.return_value = conn

        inv = mod.get_vm_inventory("qemu:///system", strict_host_key_checking=True)

        self.assertEqual(inv["terraform-hosts"]["vars"], {})


if __name__ == "__main__":
    unittest.main()
