"""How a request reached home, for the app's "Secure" row.

The ingress passes the key exchange it negotiated as X-SSL-Curve and the
client's address as X-Real-IP. Only the ingress can reach this service.
"""

import ipaddress

# The client network of the common linuxserver/wireguard image.
DEFAULT_VPN_NETWORKS = "10.13.13.0/24"

# Some nginx builds give a hybrid group's IANA number instead of its name.
POST_QUANTUM_GROUP_NUMBERS = {"0x11eb", "0x11ec", "0x11ed"}


def parse_networks(text):
    """Reads a comma-separated list of networks."""
    networks = []
    for entry in text.split(","):
        if entry.strip():
            networks.append(ipaddress.ip_network(entry.strip(), strict=False))
    return networks


def is_post_quantum(tls_group):
    """True for a hybrid ML-KEM group such as X25519MLKEM768."""
    group = tls_group.strip().lower()
    return "mlkem" in group or group in POST_QUANTUM_GROUP_NUMBERS


def is_in_networks(client_address, networks):
    """True when the address is in one of the networks."""
    try:
        address = ipaddress.ip_address(client_address.strip())
    except ValueError:
        return False
    for network in networks:
        if address in network:
            return True
    return False


def describe_connection(tls_group, client_address, vpn_networks):
    """Returns the Connection of the API."""
    tls_group = tls_group.strip()[:64] or "unknown"
    return {
        "tls_group": tls_group,
        "post_quantum": is_post_quantum(tls_group),
        "via": "vpn" if is_in_networks(client_address, vpn_networks) else "home",
    }
