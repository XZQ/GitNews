from __future__ import annotations

import json
import sqlite3
from collections.abc import Iterator
from contextlib import contextmanager
from pathlib import Path
from typing import Any

from .gharchive_hour import NORMALIZED_HOUR_SQL


class Database:
    def __init__(self, path: Path) -> None:
        self.path = path

    def initialize(self) -> None:
        self.path.parent.mkdir(parents=True, exist_ok=True)
        with self.connection() as connection:
            # WAL is persisted in the database header, so it is set here once
            # instead of on every connection().
            connection.execute("PRAGMA journal_mode = WAL")
            connection.executescript(_SCHEMA)
            self._migrate_sync_revisions(connection)

    def _migrate_sync_revisions(self, connection: sqlite3.Connection) -> None:
        """Keep legacy records and assign durable, server-owned sync cursors."""
        if self._sync_revisions_current(connection):
            return
        connection.execute("BEGIN IMMEDIATE")
        # Re-check under the write lock: another process may have finished the
        # migration between the unlocked check and this transaction.
        if self._sync_revisions_current(connection):
            return
        columns = {row["name"] for row in connection.execute("PRAGMA table_info(sync_records)")}
        if "revision" not in columns:
            connection.execute("ALTER TABLE sync_records ADD COLUMN revision INTEGER NOT NULL DEFAULT 0")
        revision = connection.execute(
            "SELECT MAX(COALESCE((SELECT MAX(revision) FROM sync_records),0),"
            "COALESCE((SELECT revision FROM sync_clock WHERE singleton=1),0))"
        ).fetchone()[0]
        legacy = connection.execute(
            "SELECT rowid FROM sync_records WHERE revision=0 "
            "ORDER BY updated_at,workspace_id,namespace,record_id"
        ).fetchall()
        for row in legacy:
            revision += 1
            connection.execute("UPDATE sync_records SET revision=? WHERE rowid=?", (revision, row[0]))
        connection.execute(
            "INSERT INTO sync_clock(singleton,revision) VALUES(1,?) "
            "ON CONFLICT(singleton) DO UPDATE SET revision=MAX(sync_clock.revision,excluded.revision)",
            (revision,),
        )
        connection.execute(
            "CREATE INDEX IF NOT EXISTS idx_sync_revision ON sync_records(workspace_id,revision)"
        )

    @staticmethod
    def _sync_revisions_current(connection: sqlite3.Connection) -> bool:
        """True when every record already carries a durable revision.

        Cheap enough to run on every startup; the full MAX()/legacy scan below
        only runs for legacy databases and first initialization.
        """
        columns = {row["name"] for row in connection.execute("PRAGMA table_info(sync_records)")}
        if "revision" not in columns:
            return False
        if connection.execute("SELECT 1 FROM sync_clock WHERE singleton=1").fetchone() is None:
            return False
        index = connection.execute(
            "SELECT 1 FROM sqlite_master WHERE type='index' AND name='idx_sync_revision'"
        ).fetchone()
        if index is None:
            return False
        legacy = connection.execute("SELECT 1 FROM sync_records WHERE revision=0 LIMIT 1").fetchone()
        return legacy is None

    @contextmanager
    def connection(self) -> Iterator[sqlite3.Connection]:
        connection = sqlite3.connect(self.path, timeout=30)
        connection.row_factory = sqlite3.Row
        connection.execute("PRAGMA foreign_keys = ON")
        try:
            yield connection
            connection.commit()
        except Exception:
            connection.rollback()
            raise
        finally:
            connection.close()

    def health(self) -> dict[str, Any]:
        with self.connection() as connection:
            row = connection.execute("SELECT sqlite_version() AS version").fetchone()
        # /health is unauthenticated: report liveness without leaking the
        # server's filesystem layout.
        return {"ok": True, "sqlite_version": row["version"]}


def json_text(value: Any) -> str:
    # allow_nan=False keeps stored payloads strict JSON; Starlette can no longer
    # render a document containing NaN/Infinity (it would 500 on every read).
    return json.dumps(value, ensure_ascii=False, separators=(",", ":"), sort_keys=True, allow_nan=False)


def parse_json(value: str) -> Any:
    return json.loads(value)


_SCHEMA = f"""
CREATE TABLE IF NOT EXISTS ai_enrichment_usage (
  day TEXT NOT NULL,
  subject TEXT NOT NULL,
  requests INTEGER NOT NULL,
  PRIMARY KEY(day, subject)
);

CREATE TABLE IF NOT EXISTS news_items (
  id TEXT PRIMARY KEY,
  title TEXT NOT NULL,
  summary TEXT NOT NULL,
  source TEXT NOT NULL,
  category TEXT NOT NULL,
  url TEXT NOT NULL,
  published_at INTEGER NOT NULL,
  content_hash TEXT NOT NULL,
  updated_at INTEGER NOT NULL
);
CREATE INDEX IF NOT EXISTS idx_news_published ON news_items(published_at DESC);
CREATE INDEX IF NOT EXISTS idx_news_source ON news_items(source, published_at DESC);

CREATE TABLE IF NOT EXISTS sync_records (
  workspace_id TEXT NOT NULL,
  namespace TEXT NOT NULL,
  record_id TEXT NOT NULL,
  payload_json TEXT NOT NULL,
  version INTEGER NOT NULL,
  deleted INTEGER NOT NULL DEFAULT 0,
  updated_at INTEGER NOT NULL,
  revision INTEGER NOT NULL DEFAULT 0,
  PRIMARY KEY(workspace_id, namespace, record_id)
);
CREATE INDEX IF NOT EXISTS idx_sync_updated ON sync_records(workspace_id, updated_at);

CREATE TABLE IF NOT EXISTS sync_clock (
  singleton INTEGER PRIMARY KEY CHECK(singleton=1),
  revision INTEGER NOT NULL CHECK(revision>=0)
);

CREATE TABLE IF NOT EXISTS workspace_members (
  workspace_id TEXT NOT NULL,
  member_id TEXT NOT NULL,
  display_name TEXT NOT NULL,
  role TEXT NOT NULL,
  updated_at INTEGER NOT NULL,
  PRIMARY KEY(workspace_id, member_id)
);

CREATE TABLE IF NOT EXISTS annotations (
  id TEXT PRIMARY KEY,
  workspace_id TEXT NOT NULL,
  item_id TEXT NOT NULL,
  author_id TEXT NOT NULL,
  body TEXT NOT NULL,
  version INTEGER NOT NULL,
  updated_at INTEGER NOT NULL
);
CREATE INDEX IF NOT EXISTS idx_annotations_item ON annotations(workspace_id, item_id, updated_at);

CREATE TABLE IF NOT EXISTS push_subscriptions (
  id TEXT PRIMARY KEY,
  workspace_id TEXT NOT NULL,
  kind TEXT NOT NULL,
  endpoint TEXT NOT NULL,
  secret TEXT,
  enabled INTEGER NOT NULL DEFAULT 1,
  created_at INTEGER NOT NULL
);
CREATE INDEX IF NOT EXISTS idx_push_subscription_workspace
  ON push_subscriptions(workspace_id, enabled);

CREATE TABLE IF NOT EXISTS push_outbox (
  id TEXT PRIMARY KEY,
  workspace_id TEXT NOT NULL,
  subscription_id TEXT NOT NULL,
  event_type TEXT NOT NULL,
  payload_json TEXT NOT NULL,
  status TEXT NOT NULL,
  attempts INTEGER NOT NULL DEFAULT 0,
  next_attempt_at INTEGER NOT NULL,
  created_at INTEGER NOT NULL,
  delivered_at INTEGER,
  FOREIGN KEY(subscription_id) REFERENCES push_subscriptions(id)
);
CREATE INDEX IF NOT EXISTS idx_push_pending ON push_outbox(status, next_attempt_at);
CREATE INDEX IF NOT EXISTS idx_push_outbox_workspace
  ON push_outbox(workspace_id, status, created_at);
CREATE INDEX IF NOT EXISTS idx_push_outbox_delivered ON push_outbox(status, delivered_at);

CREATE TABLE IF NOT EXISTS gharchive_stats (
  hour TEXT NOT NULL,
  repo TEXT NOT NULL,
  event_type TEXT NOT NULL,
  event_count INTEGER NOT NULL,
  unique_actors INTEGER NOT NULL,
  updated_at INTEGER NOT NULL,
  PRIMARY KEY(hour, repo, event_type)
);
CREATE INDEX IF NOT EXISTS idx_gharchive_repo ON gharchive_stats(repo, hour DESC);
CREATE INDEX IF NOT EXISTS idx_gharchive_hour_normalized
  ON gharchive_stats({NORMALIZED_HOUR_SQL}, event_type);

CREATE TABLE IF NOT EXISTS ingest_runs (
  id TEXT PRIMARY KEY,
  kind TEXT NOT NULL,
  status TEXT NOT NULL,
  item_count INTEGER NOT NULL,
  detail TEXT,
  started_at INTEGER NOT NULL,
  finished_at INTEGER NOT NULL
);
"""
