from __future__ import annotations

import asyncio
import gzip
import json
import tempfile
import time
import zlib
from collections import defaultdict
from collections.abc import Iterable
from typing import Any, BinaryIO

import httpx

from .db import Database
from .gharchive_hour import NORMALIZED_HOUR_SQL, archive_filename_hour, normalize_hour
from .models import GhArchiveTrend

# Hard ceilings so a hostile or corrupt hour file cannot exhaust disk or memory.
# Real hourly archives are ~30-150 MiB compressed and ~1-2 GiB decompressed.
_MAX_DOWNLOAD_BYTES = 512 * 1024 * 1024
_MAX_DECOMPRESSED_BYTES = 4 * 1024 * 1024 * 1024
_DECOMPRESS_CHUNK_BYTES = 64 * 1024
# Caps per-hour unique-actor sets so one pathological archive cannot exhaust memory.
_MAX_UNIQUE_ACTORS_PER_HOUR = 100_000


class GhArchivePayloadTooLargeError(RuntimeError):
    """Raised when an hour archive exceeds the download or decompression ceiling."""


class GhArchiveUpstreamError(RuntimeError):
    """An upstream download failure that maps to a client-facing status, not a 500."""

    def __init__(self, status_code: int, detail: str) -> None:
        super().__init__(detail)
        self.status_code = status_code
        self.detail = detail


# Upstream statuses are mapped instead of leaking as 500s.
_NOT_FOUND = httpx.codes.NOT_FOUND.value
_BAD_REQUEST = httpx.codes.BAD_REQUEST.value
_BAD_GATEWAY = httpx.codes.BAD_GATEWAY.value


# Ingesting a real hour (1-2 GiB of JSON) takes minutes of pure CPU. On the
# event loop that would stall every other request, health checks included, so
# the parse runs in a worker thread; only the download itself is asynchronous.
def _upstream_error(status_code: int) -> GhArchiveUpstreamError:
    if status_code == _NOT_FOUND:
        # GH Archive publishes each hour with a delay; asking for the current
        # or a future hour is a client mistake, not a server failure.
        return GhArchiveUpstreamError(_NOT_FOUND, "GH Archive does not have this hour yet")
    return GhArchiveUpstreamError(_BAD_GATEWAY, f"GH Archive returned HTTP {status_code}")


class GhArchiveService:
    def __init__(self, database: Database, timeout_seconds: float = 30) -> None:
        self.database = database
        self.timeout_seconds = timeout_seconds

    async def download_and_ingest(self, hour: str) -> int:
        hour = normalize_hour(hour)
        url = f"https://data.gharchive.org/{archive_filename_hour(hour)}.json.gz"
        with tempfile.SpooledTemporaryFile(max_size=64 * 1024 * 1024) as buffer:
            downloaded = 0
            async with httpx.AsyncClient(timeout=self.timeout_seconds, follow_redirects=True) as client:
                try:
                    async with client.stream("GET", url) as response:
                        if response.status_code >= _BAD_REQUEST:
                            raise _upstream_error(response.status_code)
                        async for chunk in response.aiter_bytes():
                            downloaded += len(chunk)
                            if downloaded > _MAX_DOWNLOAD_BYTES:
                                raise GhArchivePayloadTooLargeError(
                                    "gh archive download exceeds the size ceiling"
                                )
                            buffer.write(chunk)
                except httpx.RequestError as error:
                    # Timeouts, refused connections and redirect loops are an
                    # upstream outage; report it as such instead of a 500.
                    raise GhArchiveUpstreamError(_BAD_GATEWAY, "GH Archive is unreachable") from error
            buffer.seek(0)
            try:
                return await asyncio.to_thread(self.ingest_gzip, hour, buffer)
            except (gzip.BadGzipFile, EOFError, zlib.error, json.JSONDecodeError) as error:
                raise GhArchiveUpstreamError(
                    _BAD_GATEWAY, "GH Archive returned invalid archive data"
                ) from error

    def ingest_gzip(self, hour: str, payload: BinaryIO) -> int:
        with gzip.GzipFile(fileobj=payload, mode="rb") as stream:
            return self.ingest_events(hour, self._bounded_events(stream))

    @staticmethod
    def _bounded_events(stream: gzip.GzipFile) -> Iterable[dict[str, Any]]:
        # Read fixed-size chunks instead of `for line in stream`: a newline-free
        # hostile gzip stream would otherwise allocate gigabytes before the cap
        # check ever ran.
        decompressed = 0
        pending = bytearray()
        while chunk := stream.read(_DECOMPRESS_CHUNK_BYTES):
            decompressed += len(chunk)
            if decompressed > _MAX_DECOMPRESSED_BYTES:
                raise GhArchivePayloadTooLargeError(
                    "gh archive decompressed payload exceeds the size ceiling"
                )
            pending.extend(chunk)
            while (newline := pending.find(b"\n")) != -1:
                line = bytes(pending[:newline])
                del pending[: newline + 1]
                if line.strip():
                    yield json.loads(line)
        if pending.strip():
            yield json.loads(bytes(pending))

    def ingest_events(self, hour: str, events: Iterable[dict[str, Any]]) -> int:
        hour = normalize_hour(hour)
        counts: dict[tuple[str, str], int] = defaultdict(int)
        actors: dict[tuple[str, str], set[str]] = defaultdict(set)
        processed = 0
        for event in events:
            repo = (event.get("repo") or {}).get("name")
            event_type = event.get("type")
            if not isinstance(repo, str) or not isinstance(event_type, str):
                continue
            key = (repo.lower(), event_type)
            counts[key] += 1
            actor = (event.get("actor") or {}).get("login")
            if isinstance(actor, str) and len(actors[key]) < _MAX_UNIQUE_ACTORS_PER_HOUR:
                actors[key].add(actor.lower())
            processed += 1
        now = int(time.time() * 1000)
        with self.database.connection() as connection:
            # Replace the hour atomically: a crash between DELETE and INSERT
            # must not leave the hour half-empty until the next re-ingest.
            connection.execute("BEGIN IMMEDIATE")
            connection.execute(f"DELETE FROM gharchive_stats WHERE {NORMALIZED_HOUR_SQL}=?", (hour,))
            for (repo, event_type), event_count in counts.items():
                connection.execute(
                    """
                    INSERT INTO gharchive_stats(
                      hour,repo,event_type,event_count,unique_actors,updated_at
                    ) VALUES(?,?,?,?,?,?)
                    """,
                    (hour, repo, event_type, event_count, len(actors[(repo, event_type)]), now),
                )
        return processed

    def trends(
        self,
        *,
        since_hour: str,
        event_type: str | None,
        limit: int,
    ) -> list[GhArchiveTrend]:
        clauses = [f"({NORMALIZED_HOUR_SQL}) >= ?"]
        args: list[object] = [normalize_hour(since_hour)]
        if event_type:
            clauses.append("event_type = ?")
            args.append(event_type)
        with self.database.connection() as connection:
            rows = connection.execute(
                f"""
                WITH canonical AS (
                  SELECT *, {NORMALIZED_HOUR_SQL} AS canonical_hour
                  FROM gharchive_stats WHERE {" AND ".join(clauses)}
                ), latest AS (
                  SELECT *, ROW_NUMBER() OVER(
                    PARTITION BY canonical_hour,repo,event_type ORDER BY updated_at DESC,hour DESC
                  ) AS occurrence
                  FROM canonical
                )
                SELECT repo,SUM(event_count) AS event_count,SUM(unique_actors) AS unique_actors
                FROM latest WHERE occurrence=1
                GROUP BY repo ORDER BY event_count DESC,repo LIMIT ?
                """,
                [*args, limit],
            ).fetchall()
        return [GhArchiveTrend(**dict(row)) for row in rows]
