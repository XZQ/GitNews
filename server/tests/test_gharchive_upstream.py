import gzip
import json
import threading

import httpx
import pytest

from app import gharchive_service as gharchive_module
from app.gharchive_hour import NORMALIZED_HOUR_SQL
from conftest import mock_async_client


async def test_ingest_runs_off_the_event_loop(client, monkeypatch):
    payload = gzip.compress(
        json.dumps({"type": "WatchEvent", "repo": {"name": "owner/repo"}, "actor": {"login": "a"}}).encode()
    )
    mock_async_client(monkeypatch, lambda request: httpx.Response(200, content=payload))
    service = client.app.state.gharchive
    threads = []
    real_ingest = service.ingest_gzip
    monkeypatch.setattr(
        service,
        "ingest_gzip",
        lambda hour, stream: (threads.append(threading.get_ident()), real_ingest(hour, stream))[1],
    )
    # A real hour is minutes of pure CPU; on the event loop it would stall every
    # other request, health checks included.
    assert await service.download_and_ingest("2026-10-12-01") == 1
    assert threads != [threading.get_ident()]


@pytest.mark.parametrize(
    ("upstream", "expected", "detail"),
    [
        (httpx.Response(404, text="Not Found"), 404, "does not have this hour"),
        (httpx.Response(503, text="Maintenance"), 502, "HTTP 503"),
    ],
)
async def test_upstream_statuses_map_instead_of_500(
    client, auth_headers, monkeypatch, upstream, expected, detail
):
    mock_async_client(monkeypatch, lambda request: upstream)
    response = client.post("/v1/gharchive/ingest", headers=auth_headers, json={"hour": "2026-10-12-01"})
    assert response.status_code == expected
    assert detail in response.json()["detail"]


async def test_unreachable_upstream_is_502(client, auth_headers, monkeypatch):
    def refuse(request):
        raise httpx.ConnectError("connection refused", request=request)

    mock_async_client(monkeypatch, refuse)
    response = client.post("/v1/gharchive/ingest", headers=auth_headers, json={"hour": "2026-10-12-01"})
    assert response.status_code == 502
    assert response.json()["detail"] == "GH Archive is unreachable"


@pytest.mark.parametrize(
    "body",
    [
        b"not-a-gzip-stream",
        gzip.compress(b"{not-valid-json\n"),
    ],
)
async def test_corrupt_upstream_archive_is_502(client, auth_headers, monkeypatch, body):
    mock_async_client(monkeypatch, lambda request: httpx.Response(200, content=body))
    response = client.post("/v1/gharchive/ingest", headers=auth_headers, json={"hour": "2026-10-12-01"})
    assert response.status_code == 502
    assert "invalid archive" in response.json()["detail"]


async def test_newline_free_oversized_gzip_aborts_before_buffering_whole_stream(
    client, auth_headers, monkeypatch
):
    monkeypatch.setattr(gharchive_module, "_MAX_DECOMPRESSED_BYTES", 1024)
    monkeypatch.setattr(gharchive_module, "_DECOMPRESS_CHUNK_BYTES", 256)
    payload = gzip.compress(b"x" * 4096)
    mock_async_client(monkeypatch, lambda request: httpx.Response(200, content=payload))
    response = client.post("/v1/gharchive/ingest", headers=auth_headers, json={"hour": "2026-10-12-01"})
    assert response.status_code == 413


def test_trend_window_uses_the_normalized_hour_index(client):
    database = client.app.state.database
    with database.connection() as connection:
        plan = " ".join(
            row["detail"]
            for row in connection.execute(
                "EXPLAIN QUERY PLAN SELECT hour FROM gharchive_stats "
                f"WHERE ({NORMALIZED_HOUR_SQL}) >= ? AND event_type = ?",
                ("2026-10-01-00", "WatchEvent"),
            )
        )
    # The window predicate is an expression over the stored hour; without a
    # matching expression index every trend query would scan the whole table.
    assert "idx_gharchive_hour_normalized" in plan, plan
