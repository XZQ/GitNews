from __future__ import annotations

import ipaddress
import socket
from dataclasses import dataclass
from urllib.parse import urlsplit

import httpx

# 出站投递只允许 http/https；file://、gopher:// 等协议一律拒绝。
_ALLOWED_SCHEMES = {"http", "https"}


class UnsafeWebhookEndpointError(ValueError):
    """Raised when a webhook endpoint is malformed or targets a non-public address."""


@dataclass(frozen=True, slots=True)
class PinnedWebhookEndpoint:
    """A delivery route to the address that was just validated as public.

    ``url`` connects to the pinned IP instead of resolving the hostname again:
    a second lookup is exactly the window a DNS-rebinding attack needs. ``host``
    and ``sni_hostname`` keep the registered hostname so virtual-host routing
    and TLS certificate verification still see it.
    """

    url: httpx.URL
    host: str
    sni_hostname: str | None


def validate_webhook_endpoint(endpoint: str, *, allow_private: bool = False) -> PinnedWebhookEndpoint | None:
    """Reject malformed webhook URLs and, by default, non-public targets.

    Called once at subscription time for fast feedback and again right before
    each delivery, so a hostname that later resolves to an internal address
    (DNS rebinding) is still blocked. For a public endpoint it returns the pin
    for that delivery: only connecting to the address that was just checked
    stops a second lookup from answering with an internal address between the
    check and the connect. ``None`` is returned when private targets are
    allowed, because those deliveries keep connecting directly. Self-hosters
    who deliberately deliver to LAN services can opt out via
    GITHUB_NEWS_WEBHOOK_ALLOW_PRIVATE.
    """
    try:
        parts = urlsplit(endpoint)
    except ValueError as error:
        # urlsplit itself rejects malformed URLs (e.g. an unterminated IPv6
        # literal); surface them as an unsafe endpoint, not a 500.
        raise UnsafeWebhookEndpointError("webhook endpoint is not a valid URL") from error
    if parts.scheme not in _ALLOWED_SCHEMES:
        raise UnsafeWebhookEndpointError("webhook endpoint must use http or https")
    if not parts.hostname:
        raise UnsafeWebhookEndpointError("webhook endpoint must include a host")
    if parts.username is not None or parts.password is not None:
        raise UnsafeWebhookEndpointError("webhook endpoint must not embed credentials")
    if allow_private:
        return None
    try:
        # The HTTP client normalizes URLs its own way (IDNA, default ports,
        # bracketed IPv6, port syntax); resolve and pin the exact spelling it
        # would have connected to.
        url = httpx.URL(endpoint)
    except httpx.InvalidURL as error:
        raise UnsafeWebhookEndpointError("webhook endpoint is not a valid URL") from error
    hostname = url.raw_host.decode("ascii")
    try:
        infos = socket.getaddrinfo(hostname, None, proto=socket.IPPROTO_TCP)
    except (OSError, UnicodeError) as error:
        # gaierror is an OSError; IDNA label errors surface as UnicodeError.
        raise UnsafeWebhookEndpointError("webhook host does not resolve") from error
    addresses: list[str] = []
    for info in infos:
        address = ipaddress.ip_address(info[4][0])
        # IPv4-mapped IPv6 (::ffff:10.0.0.1) must be judged by its embedded
        # IPv4 address, otherwise private ranges slip through the IPv6 table.
        # The plain IPv4 spelling also connects from IPv4-only hosts.
        mapped = getattr(address, "ipv4_mapped", None)
        if mapped is not None:
            address = mapped
        if not address.is_global:
            raise UnsafeWebhookEndpointError("webhook endpoint must resolve to a public address")
        addresses.append(str(address))
    if not addresses:
        raise UnsafeWebhookEndpointError("webhook host does not resolve")
    # One address is pinned per delivery. Prefer IPv4: an unpinned connection
    # fell back across every answer (happy eyeballs), and a host without an
    # IPv6 route must keep the address family it can actually reach.
    address = next((value for value in addresses if ":" not in value), addresses[0])
    return PinnedWebhookEndpoint(
        url=url.copy_with(host=address),
        host=url.netloc.decode("ascii"),
        # httpcore reads the extension only for the https handshake.
        sni_hostname=hostname if url.scheme == "https" else None,
    )
