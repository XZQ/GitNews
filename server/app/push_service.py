from __future__ import annotations

import asyncio
import hashlib
import hmac
import sqlite3
import time
import uuid

import httpx

from .db import Database, json_text, parse_json
from .models import PushEventInput, PushSubscriptionInput
from .webhook_security import PinnedWebhookEndpoint, UnsafeWebhookEndpointError, validate_webhook_endpoint

# Dead-letter after this many attempts instead of retrying dead endpoints forever.
_MAX_ATTEMPTS = 12
# Keep delivered rows 7 days for reconciliation and failed rows 30 days for
# operator inspection, then prune so the outbox cannot grow without bound.
_DELIVERED_RETENTION_MS = 7 * 24 * 3600 * 1000
_FAILED_RETENTION_MS = 30 * 24 * 3600 * 1000
# Gateway rows (fcm/apns/wns) and rows of disabled subscriptions are never
# dispatched by this server. Without a gateway or a re-subscription they would
# pile up forever; a month-old notification is no longer worth delivering, so
# expire them like failed rows.
_UNDELIVERABLE_RETENTION_MS = _FAILED_RETENTION_MS


class SubscriptionOwnershipError(Exception):
    """Raised when a subscription id already belongs to another workspace."""

    def __init__(self, subscription_id: str) -> None:
        super().__init__(f"subscription id already exists in another workspace: {subscription_id}")
        self.subscription_id = subscription_id


class PushService:
    def __init__(
        self,
        database: Database,
        timeout_seconds: float = 30,
        *,
        allow_private_webhooks: bool = False,
        transport: httpx.AsyncBaseTransport | None = None,
    ) -> None:
        self.database = database
        self.timeout_seconds = timeout_seconds
        self.allow_private_webhooks = allow_private_webhooks
        # Injectable for tests; production uses the default network transport.
        self.transport = transport

    def subscribe(self, workspace_id: str, value: PushSubscriptionInput) -> dict[str, object]:
        if value.kind == "webhook":
            validate_webhook_endpoint(value.endpoint, allow_private=self.allow_private_webhooks)
        now = _now()
        with self.database.connection() as connection:
            # Subscription ids are client-supplied: scope the upsert to the
            # caller's workspace so an id collision from another workspace
            # cannot hijack the endpoint/secret of an existing subscription.
            connection.execute(
                """
                INSERT INTO push_subscriptions(id,workspace_id,kind,endpoint,secret,enabled,created_at)
                VALUES(?,?,?,?,?,1,?)
                ON CONFLICT(id) DO UPDATE SET
                  kind=excluded.kind, endpoint=excluded.endpoint,
                  secret=excluded.secret, enabled=1
                WHERE push_subscriptions.workspace_id=excluded.workspace_id
                """,
                (value.id, workspace_id, value.kind, value.endpoint, value.secret, now),
            )
            owner = connection.execute(
                "SELECT workspace_id,created_at FROM push_subscriptions WHERE id=?",
                (value.id,),
            ).fetchone()
        if owner is not None and owner["workspace_id"] != workspace_id:
            raise SubscriptionOwnershipError(value.id)
        # The caller supplied the secret; echoing it back only widens where it
        # can leak (logs, proxies), so confirm everything else instead.
        return {
            "workspace_id": workspace_id,
            "id": value.id,
            "kind": value.kind,
            "endpoint": value.endpoint,
            "enabled": True,
            # An update (including re-enabling a disabled subscription) must
            # not reset the creation time, so report what the upsert kept.
            "created_at": owner["created_at"] if owner is not None else now,
        }

    def unsubscribe(self, workspace_id: str, subscription_id: str) -> bool:
        """Disable a subscription of this workspace; False when no such id exists.

        The row is kept (outbox rows reference it) and re-subscribing with the
        same id re-enables it, so this is an update rather than a delete.
        """
        with self.database.connection() as connection:
            changed = connection.execute(
                "UPDATE push_subscriptions SET enabled=0 WHERE id=? AND workspace_id=?",
                (subscription_id, workspace_id),
            ).rowcount
        return changed == 1

    def enqueue(self, workspace_id: str, event: PushEventInput) -> int:
        with self.database.connection() as connection:
            return self._enqueue_in_transaction(workspace_id, event, connection)

    def _enqueue_in_transaction(
        self, workspace_id: str, event: PushEventInput, connection: sqlite3.Connection
    ) -> int:
        now = _now()
        count = 0
        subscriptions = connection.execute(
            "SELECT id FROM push_subscriptions WHERE workspace_id=? AND enabled=1",
            (workspace_id,),
        ).fetchall()
        for subscription in subscriptions:
            connection.execute(
                """
                INSERT INTO push_outbox(
                  id,workspace_id,subscription_id,event_type,payload_json,status,
                  attempts,next_attempt_at,created_at
                ) VALUES(?,?,?,?,?,'pending',0,?,?)
                """,
                (
                    uuid.uuid4().hex,
                    workspace_id,
                    subscription["id"],
                    event.event_type,
                    json_text(event.payload),
                    now,
                    now,
                ),
            )
            count += 1
        return count

    def enqueue_all_workspaces(
        self, event: PushEventInput, *, connection: sqlite3.Connection | None = None
    ) -> int:
        """Reuse an ingestion transaction instead of opening nested SQLite writers."""
        if connection is None:
            with self.database.connection() as owned_connection:
                return self.enqueue_all_workspaces(event, connection=owned_connection)
        workspace_ids = [
            row["workspace_id"]
            for row in connection.execute(
                "SELECT DISTINCT workspace_id FROM push_subscriptions WHERE enabled=1"
            )
        ]
        return sum(
            self._enqueue_in_transaction(workspace_id, event, connection) for workspace_id in workspace_ids
        )

    def outbox(self, workspace_id: str, *, status: str, limit: int) -> list[dict[str, object]]:
        with self.database.connection() as connection:
            rows = connection.execute(
                """
                SELECT o.*,s.kind,s.endpoint FROM push_outbox o
                JOIN push_subscriptions s ON s.id=o.subscription_id
                WHERE o.workspace_id=? AND o.status=? ORDER BY o.created_at LIMIT ?
                """,
                (workspace_id, status, limit),
            ).fetchall()
        return [
            {
                **{key: value for key, value in dict(row).items() if key != "payload_json"},
                "payload": parse_json(row["payload_json"]),
            }
            for row in rows
        ]

    def acknowledge(self, workspace_id: str, event_id: str) -> bool:
        with self.database.connection() as connection:
            # Only pending rows may be acknowledged; delivered/failed rows keep
            # their terminal state so a replayed ack cannot rewrite history.
            changed = connection.execute(
                """
                UPDATE push_outbox SET status='delivered',delivered_at=?
                WHERE id=? AND workspace_id=? AND status='pending'
                """,
                (_now(), event_id, workspace_id),
            ).rowcount
        return changed == 1

    async def dispatch_webhooks(self) -> int:
        now = _now()
        with self.database.connection() as connection:
            rows = connection.execute(
                """
                SELECT o.*,s.endpoint,s.secret FROM push_outbox o
                JOIN push_subscriptions s ON s.id=o.subscription_id
                WHERE o.status='pending' AND o.next_attempt_at<=? AND s.kind='webhook' AND s.enabled=1
                ORDER BY o.created_at LIMIT 100
                """,
                (now,),
            ).fetchall()
        delivered = 0
        # Outcomes are persisted in one transaction after the batch. A crash
        # before that replays the batch; receivers already deduplicate by
        # X-GitHub-News-Event-Id for the equivalent crash between POST and mark.
        marks: list[tuple[str, str, int]] = []
        # One DNS check per endpoint per batch: getaddrinfo blocks, and rows
        # for the same subscription would otherwise re-resolve identically.
        unsafe_endpoints: set[str] = set()
        # Each validated endpoint maps to the route its delivery must take
        # (None when private targets are allowed and delivery stays direct).
        routes: dict[str, PinnedWebhookEndpoint | None] = {}
        async with httpx.AsyncClient(timeout=self.timeout_seconds, transport=self.transport) as client:
            for row in rows:
                endpoint = row["endpoint"]
                if endpoint not in routes and endpoint not in unsafe_endpoints:
                    # Re-validate at delivery time: DNS may have changed since
                    # subscription (rebinding), and unsafe targets are
                    # dead-lettered instead of retried.
                    try:
                        routes[endpoint] = await asyncio.to_thread(
                            validate_webhook_endpoint, endpoint, allow_private=self.allow_private_webhooks
                        )
                    except UnsafeWebhookEndpointError:
                        unsafe_endpoints.add(endpoint)
                if endpoint in unsafe_endpoints:
                    marks.append(("failed", row["id"], row["attempts"]))
                    continue
                body = row["payload_json"].encode()
                headers = {
                    "Content-Type": "application/json",
                    "X-GitHub-News-Event": row["event_type"],
                    # Stable outbox id so receivers can deduplicate at-least-once
                    # redeliveries (a crash after POST but before _mark).
                    "X-GitHub-News-Event-Id": row["id"],
                }
                if row["secret"]:
                    headers["X-GitHub-News-Signature"] = hmac.new(
                        row["secret"].encode(), body, hashlib.sha256
                    ).hexdigest()
                try:
                    response = await _post(client, endpoint, routes[endpoint], body, headers)
                    response.raise_for_status()
                    marks.append(("delivered", row["id"], 0))
                    delivered += 1
                except Exception:  # noqa: BLE001 - retries are persisted
                    marks.append(("retry", row["id"], row["attempts"] + 1))
        self._persist_marks(marks)
        self._prune()
        return delivered

    def _persist_marks(self, marks: list[tuple[str, str, int]]) -> None:
        if not marks:
            return
        now = _now()
        with self.database.connection() as connection:
            for outcome, event_id, attempts in marks:
                if outcome == "delivered":
                    connection.execute(
                        "UPDATE push_outbox SET status='delivered',delivered_at=? WHERE id=?",
                        (now, event_id),
                    )
                elif outcome == "failed" or attempts >= _MAX_ATTEMPTS:
                    connection.execute(
                        "UPDATE push_outbox SET status='failed',attempts=?,next_attempt_at=? WHERE id=?",
                        (attempts, now, event_id),
                    )
                else:
                    delay = min(3600, 30 * (2 ** min(attempts, 7))) * 1000
                    connection.execute(
                        "UPDATE push_outbox SET attempts=?,next_attempt_at=? WHERE id=?",
                        (attempts, now + delay, event_id),
                    )

    def _prune(self) -> None:
        now = _now()
        with self.database.connection() as connection:
            connection.execute(
                "DELETE FROM push_outbox WHERE status='delivered' AND delivered_at<?",
                (now - _DELIVERED_RETENTION_MS,),
            )
            connection.execute(
                "DELETE FROM push_outbox WHERE status='failed' AND next_attempt_at<?",
                (now - _FAILED_RETENTION_MS,),
            )
            connection.execute(
                """
                DELETE FROM push_outbox WHERE status='pending' AND created_at<?
                  AND subscription_id IN(
                    SELECT id FROM push_subscriptions WHERE kind<>'webhook' OR enabled=0
                  )
                """,
                (now - _UNDELIVERABLE_RETENTION_MS,),
            )


async def _post(
    client: httpx.AsyncClient,
    endpoint: str,
    route: PinnedWebhookEndpoint | None,
    body: bytes,
    headers: dict[str, str],
) -> httpx.Response:
    """POST the signed body, connecting to the address that was just validated.

    Resolving the hostname again at connect time would let DNS rebinding swap
    in an internal address between the check and the connection, so the request
    URL targets the pinned IP while the registered hostname still drives
    virtual-host routing (``Host``) and the TLS handshake (SNI plus certificate
    check; verification stays on). ``route`` is None when private targets are
    allowed; those deliveries keep the direct POST.
    """
    if route is None:
        return await client.post(endpoint, content=body, headers=headers)
    request = client.build_request(
        "POST",
        route.url,
        content=body,
        headers={**headers, "Host": route.host},
        extensions={"sni_hostname": route.sni_hostname} if route.sni_hostname else None,
    )
    return await client.send(request)


def _now() -> int:
    return int(time.time() * 1000)
