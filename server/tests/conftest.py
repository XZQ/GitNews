import socket
import threading
from contextlib import contextmanager
from pathlib import Path
from types import SimpleNamespace

import httpx
import pytest
from fastapi.testclient import TestClient

from app.config import Settings
from app.db import Database
from app.feeds import FeedIngestor
from app.main import create_app
from app.models import NewsItem


@pytest.fixture(autouse=True)
def public_example_dns(monkeypatch):
    """Resolve the documentation host without touching the network.

    Webhook validation resolves the host and rejects non-public addresses, so
    the suite must not depend on real DNS for ``example.com`` (offline or
    sinkholing resolvers would turn the happy paths into 400s). Every other host
    still uses the system resolver, which keeps the literal private-address
    assertions meaningful.
    """
    real_getaddrinfo = socket.getaddrinfo

    def getaddrinfo(host, *args, **kwargs):
        if host == "example.com":
            return [(socket.AF_INET, socket.SOCK_STREAM, socket.IPPROTO_TCP, "", ("93.184.216.34", 0))]
        return real_getaddrinfo(host, *args, **kwargs)

    monkeypatch.setattr(socket, "getaddrinfo", getaddrinfo)


@pytest.fixture
def settings(tmp_path: Path) -> Settings:
    return Settings(
        database_path=tmp_path / "test.db",
        master_key="test-secret",
        scheduler_enabled=False,
        ingest_interval_seconds=900,
        push_interval_seconds=30,
        request_timeout_seconds=5,
    )


@pytest.fixture
def client(settings: Settings) -> TestClient:
    with TestClient(create_app(settings)) as test_client:
        yield test_client


@pytest.fixture
def auth_headers() -> dict[str, str]:
    return {
        "Authorization": "Bearer test-secret",
        "X-Workspace-ID": "workspace-a",
    }


def persist_news(database: Database, items: list[NewsItem]) -> list[NewsItem]:
    """Store fixture articles the way the ingestion transaction does."""
    with database.connection() as connection:
        connection.execute("BEGIN IMMEDIATE")
        return FeedIngestor(database).persist_in_transaction(items, connection)


def mock_async_client(monkeypatch, handler) -> list[httpx.Request]:
    """Route every httpx.AsyncClient request through handler; returns seen requests."""
    requests: list[httpx.Request] = []

    def record(request: httpx.Request) -> httpx.Response:
        requests.append(request)
        return handler(request)

    original = httpx.AsyncClient
    monkeypatch.setattr(
        httpx, "AsyncClient", lambda **kwargs: original(transport=httpx.MockTransport(record), **kwargs)
    )
    return requests


class CoordinatedDatabase:
    """Database stand-in that forces two concurrent writers to interleave.

    The "high" writer (``thread.version == 3``) pauses right after its SELECT
    until the "low" writer (``thread.version == 2``) has entered BEGIN
    IMMEDIATE; the low writer's BEGIN then blocks on SQLite's write lock until
    high commits, so the low writer's version check must observe high's row.
    """

    def __init__(self, base: Database, is_select) -> None:
        self.base = base
        self.is_select = is_select
        self.thread = threading.local()
        self.high_selected = threading.Event()
        self.low_entered = threading.Event()
        self.high_committed = threading.Event()

    @contextmanager
    def connection(self):
        with self.base.connection() as connection:
            yield _CoordinatedConnection(self, connection)
        if getattr(self.thread, "version", None) == 3:
            self.high_committed.set()


class _CoordinatedConnection:
    def __init__(self, owner: CoordinatedDatabase, connection) -> None:
        self.owner = owner
        self.connection = connection

    def execute(self, query, parameters=()):
        if query == "BEGIN IMMEDIATE" and getattr(self.owner.thread, "version", None) == 2:
            self.owner.low_entered.set()
        cursor = self.connection.execute(query, parameters)
        if self.owner.is_select(query):
            return _CoordinatedCursor(self.owner, cursor)
        return cursor


class _CoordinatedCursor:
    def __init__(self, owner: CoordinatedDatabase, cursor) -> None:
        self.owner = owner
        self.cursor = cursor
        self.paused = False

    def fetchone(self):
        row = self.cursor.fetchone()
        if not self.paused:
            self.paused = True
            if getattr(self.owner.thread, "version", None) == 3:
                self.owner.high_selected.set()
                assert self.owner.low_entered.wait(5)
            else:
                self.owner.low_entered.set()
                assert self.owner.high_committed.wait(5)
        return row

    def __getattr__(self, name):
        return getattr(self.cursor, name)


@pytest.fixture
def gateway_event(client, auth_headers) -> SimpleNamespace:
    """A workspace subscribed to an fcm gateway kind with one pending event."""
    subscription = {"id": "device-1", "kind": "fcm", "endpoint": "device-token"}
    assert (
        client.put("/v1/push/subscriptions/device-1", headers=auth_headers, json=subscription).status_code
        == 200
    )
    event = {"event_type": "news.created", "payload": {"item_id": "news-1"}}
    assert client.post("/v1/push/events", headers=auth_headers, json=event).json() == {"enqueued": 1}
    event_id = client.get("/v1/push/outbox", headers=auth_headers).json()[0]["id"]
    return SimpleNamespace(event_id=event_id)
