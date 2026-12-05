from ipaddress import IPv6Address, ip_address

from django.conf import settings


def _parse_ip(value):
    if not value or "%" in value:
        return None
    try:
        address = ip_address(value)
    except ValueError:
        return None
    if isinstance(address, IPv6Address) and address.ipv4_mapped is not None:
        return address.ipv4_mapped
    return address


def client_address(request):
    peer = _parse_ip(request.META.get("REMOTE_ADDR"))
    if peer is None:
        return ""
    if any(peer in network for network in settings.AUTH_TRUSTED_PROXY_NETWORKS):
        # Traefik appends the address of its client at the end of this header.
        forwarded = request.headers.get("X-Forwarded-For", "")
        client = _parse_ip(forwarded.rsplit(",", 1)[-1].strip())
        if client is not None:
            return str(client)
    return str(peer)
