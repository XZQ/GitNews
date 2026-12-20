import time

import httpx

from app.db import Database
from app.models import PushEventInput, PushSubscriptionInput
from app.push_service import PushService


def make_service(database: Database, handler=None, *, allow_private: bool = False) -> PushService:
    transport = httpx.MockTransport(handler) if handler is not None else None
    return PushService(database, timeout_seconds=5, allow_private_webhooks=allow_private, transport=transport)


async def test_delivery_connects_to_the_validated_address(client):
    database = client.app.state.database
    received = []

    def handler(request: httpx.Request) -> httpx.Response:
        received.append(request)
        return httpx.Response(200)

    service = make_service(database, handler)
    service.subscribe(
        "a",
        PushSubscriptionInput(id="hook-1", kind="webhook", endpoint="https://example.com/hook", secret="s"),
    )
    service.enqueue("a", PushEventInput(event_type="news.created", payload={"item_id": "n1"}))
    assert await service.dispatch_webhooks() == 1
    request = received[0]
    # The connection targets the address that just passed the public check (a
    # second DNS lookup would reopen the rebinding window), while the
    # registered hostname still drives virtual-host routing and the TLS handshake.
    assert request.url.host == "93.184.216.34"
    assert request.url.path == "/hook"
    assert request.headers["Host"] == "example.com"
    assert request.extensions["sni_hostname"] == "example.com"


async def test_private_opt_in_delivers_directly_to_the_registered_host(client):
    database = client.app.state.database
    received = []
    service = make_service(
        database, lambda request: (received.append(request), httpx.Response(200))[1], allow_private=True
    )
    service.subscribe(
        "a", PushSubscriptionInput(id="hook-1", kind="webhook", endpoint="http://127.0.0.1:8080/hook")
    )
    service.enqueue("a", PushEventInput(event_type="t", payload={}))
    assert await service.dispatch_webhooks() == 1
    # The LAN address is the destination itself: no pin, no TLS name.
    assert str(received[0].url) == "http://127.0.0.1:8080/hook"
    assert "sni_hostname" not in received[0].extensions


def test_subscribe_update_keeps_the_original_creation_time(client):
    database = client.app.state.database
    service = make_service(database)
    first = service.subscribe(
        "a", PushSubscriptionInput(id="hook-1", kind="webhook", endpoint="https://example.com/hook")
    )
    with database.connection() as connection:
        original = first["created_at"] - 60_000
        connection.execute("UPDATE push_subscriptions SET created_at=? WHERE id='hook-1'", (original,))

    updated = service.subscribe(
        "a", PushSubscriptionInput(id="hook-1", kind="webhook", endpoint="https://example.com/other")
    )
    # An update must not look like a brand-new subscription.
    assert updated["created_at"] == original
    assert updated["endpoint"] == "https://example.com/other"


async def test_unsubscribe_disables_without_deleting_and_resubscribe_reenables(client, auth_headers):
    database = client.app.state.database
    service = make_service(database, lambda request: httpx.Response(200))
    created = service.subscribe(
        "workspace-a", PushSubscriptionInput(id="hook-1", kind="webhook", endpoint="https://example.com/hook")
    )
    service.enqueue("workspace-a", PushEventInput(event_type="news.created", payload={"item_id": "n1"}))

    response = client.delete("/v1/push/subscriptions/hook-1", headers=auth_headers)
    assert response.status_code == 200
    assert response.json() == {"id": "hook-1", "enabled": False}
    # Unknown ids and another workspace's id look identical: ownership must not leak.
    assert client.delete("/v1/push/subscriptions/missing", headers=auth_headers).status_code == 404
    assert (
        client.delete(
            "/v1/push/subscriptions/hook-1", headers={**auth_headers, "X-Workspace-ID": "workspace-b"}
        ).status_code
        == 404
    )

    # Already-queued rows wait instead of being delivered to a disabled
    # subscription, and new events are no longer fanned out to it.
    assert await service.dispatch_webhooks() == 0
    assert len(service.outbox("workspace-a", status="pending", limit=10)) == 1
    assert service.enqueue("workspace-a", PushEventInput(event_type="t", payload={})) == 0

    # The row is kept because outbox entries reference it; the same id comes back enabled.
    restored = client.put(
        "/v1/push/subscriptions/hook-1",
        headers=auth_headers,
        json={"id": "hook-1", "kind": "webhook", "endpoint": "https://example.com/hook"},
    )
    assert restored.status_code == 200
    assert restored.json()["enabled"] is True
    assert restored.json()["created_at"] == created["created_at"]
    assert await service.dispatch_webhooks() == 1


async def test_stale_rows_of_disabled_subscriptions_are_pruned(client):
    database = client.app.state.database
    service = make_service(database, lambda request: httpx.Response(200))
    service.subscribe(
        "a", PushSubscriptionInput(id="hook-1", kind="webhook", endpoint="https://example.com/hook")
    )
    service.enqueue("a", PushEventInput(event_type="t", payload={}))
    event_id = service.outbox("a", status="pending", limit=10)[0]["id"]
    service.unsubscribe("a", "hook-1")
    with database.connection() as connection:
        connection.execute(
            "UPDATE push_outbox SET created_at=? WHERE id=?",
            (int(time.time() * 1000) - 31 * 24 * 3600 * 1000, event_id),
        )
    await service.dispatch_webhooks()
    assert service.outbox("a", status="pending", limit=10) == []
