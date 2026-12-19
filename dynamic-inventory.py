#!/usr/bin/env python3
"""Ansible dynamic inventory for local QEMU/KVM libvirt domains."""

import argparse
import json
import os
import sys
import xml.etree.ElementTree as ET

import libvirt

DEFAULT_SSH_COMMON_ARGS = "-o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null"


def _suppress_libvirt_errors(_ctx: object, _err: object) -> None:
    """Silence libvirt C-library stderr output; Python code handles exceptions explicitly."""


def open_libvirt_connection(uri: str) -> tuple["libvirt.virConnect | None", bool]:
    """Open a libvirt connection, preferring read-write for guest-agent queries.

    Returns ``(conn, can_query_agent)``. ``virDomainInterfaceAddresses`` requires
    a read-write connection; if only read-only access is available, fall back to
    ``openReadOnly`` and rely on DHCP leases without triggering libvirt errors.
    """
    try:
        conn = libvirt.open(uri)
    except libvirt.libvirtError:
        conn = None

    if conn is not None:
        return conn, True

    try:
        conn = libvirt.openReadOnly(uri)
        if conn is not None:
            return conn, False
    except libvirt.libvirtError as exc:
        sys.stderr.write(f"Failed to connect to {uri}: {exc}\n")
        return None, False

    sys.stderr.write(f"Failed to open connection to {uri}\n")
    return None, False


def get_domain_macs(domain: "libvirt.virDomain") -> set[str]:
    """Extract lowercase MAC addresses from a domain's XML definition."""
    macs: set[str] = set()
    try:
        root = ET.fromstring(domain.XMLDesc(0))
        for mac_elem in root.findall("./devices/interface/mac"):
            addr = mac_elem.get("address")
            if addr:
                macs.add(addr.lower())
    except (libvirt.libvirtError, ET.ParseError):
        pass
    return macs


def collect_dhcp_leases(conn: "libvirt.virConnect") -> tuple[dict[str, str], dict[str, str]]:
    """Collect active DHCP leases across all active libvirt networks."""
    by_mac: dict[str, str] = {}
    by_host: dict[str, str] = {}

    try:
        networks = conn.listAllNetworks(libvirt.VIR_CONNECT_LIST_NETWORKS_ACTIVE)
    except libvirt.libvirtError:
        networks = []

    # Prioritize terraform-network if multiple networks exist
    networks.sort(key=lambda n: 0 if n.name() == "terraform-network" else 1)

    for net in networks:
        try:
            for lease in net.DHCPLeases():
                ipaddr = lease.get("ipaddr")
                if not ipaddr or ipaddr == "127.0.0.1":
                    continue
                mac = (lease.get("mac") or "").lower()
                hostname = lease.get("hostname") or ""
                if mac and mac not in by_mac:
                    by_mac[mac] = ipaddr
                if hostname and hostname not in by_host:
                    by_host[hostname] = ipaddr
        except libvirt.libvirtError:
            continue

    return by_mac, by_host


def discover_agent_ipv4(domain: "libvirt.virDomain") -> str | None:
    """Query QEMU guest agent for the first non-loopback IPv4 address."""
    try:
        ifaces = domain.interfaceAddresses(
            libvirt.VIR_DOMAIN_INTERFACE_ADDRESSES_SRC_AGENT,
            0,
        )
        for iface in ifaces.values():
            for addr in iface.get("addrs") or []:
                if (
                    addr.get("type") == libvirt.VIR_IP_ADDR_TYPE_IPV4
                    and addr.get("addr")
                    and addr["addr"] != "127.0.0.1"
                ):
                    return addr["addr"]
    except libvirt.libvirtError:
        pass
    return None


def get_vm_inventory(uri: str, *, strict_host_key_checking: bool = False) -> dict:
    """Return Ansible dynamic inventory dictionary for running libvirt domains."""
    group_vars: dict[str, str] = {}
    if not strict_host_key_checking:
        group_vars["ansible_ssh_common_args"] = DEFAULT_SSH_COMMON_ARGS

    inventory: dict = {
        "terraform-hosts": {"hosts": [], "vars": group_vars},
        "_meta": {"hostvars": {}},
    }

    libvirt.registerErrorHandler(_suppress_libvirt_errors, None)
    conn, can_query_agent = open_libvirt_connection(uri)
    if conn is None:
        return inventory

    try:
        leases_by_mac, leases_by_host = collect_dhcp_leases(conn)

        try:
            domains = conn.listAllDomains(libvirt.VIR_CONNECT_LIST_DOMAINS_ACTIVE)
        except libvirt.libvirtError:
            domains = []

        for domain in sorted(domains, key=lambda d: d.name()):
            name = domain.name()
            ip_address = discover_agent_ipv4(domain) if can_query_agent else None

            if not ip_address:
                for mac in get_domain_macs(domain):
                    if mac in leases_by_mac:
                        ip_address = leases_by_mac[mac]
                        break

            if not ip_address:
                ip_address = leases_by_host.get(name)

            if not ip_address:
                continue

            inventory["terraform-hosts"]["hosts"].append(name)
            inventory["_meta"]["hostvars"][name] = {"ansible_host": ip_address}
    finally:
        conn.close()

    return inventory


def main() -> None:
    parser = argparse.ArgumentParser(description="Libvirt QEMU/KVM Ansible dynamic inventory")
    parser.add_argument("--list", action="store_true", help="Output full inventory JSON")
    parser.add_argument("--host", help="Output hostvars JSON for a single host")
    parser.add_argument(
        "--uri",
        default=os.environ.get("LIBVIRT_DEFAULT_URI", "qemu:///system"),
        help="Libvirt connection URI (default: qemu:///system)",
    )
    parser.add_argument(
        "--strict-host-key-checking",
        action="store_true",
        default=os.environ.get("LIBVIRT_INVENTORY_STRICT_HOST_KEY_CHECKING", "").lower()
        in {"1", "true", "yes"},
        help="Do not disable SSH StrictHostKeyChecking/UserKnownHostsFile in group vars",
    )
    args = parser.parse_args()

    inv = get_vm_inventory(
        args.uri,
        strict_host_key_checking=args.strict_host_key_checking,
    )
    if args.host:
        hostvars = inv.get("_meta", {}).get("hostvars", {}).get(args.host, {})
        print(json.dumps(hostvars, indent=2))
    else:
        print(json.dumps(inv, indent=2))


if __name__ == "__main__":
    main()
