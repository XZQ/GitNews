from __future__ import annotations

import sqlite3

from .db import Database, json_text, parse_json
from .models import SyncPushResult, SyncRecord, SyncRecordInput
from .sync_cursor import decode_cursor, encode_cursor

# SQLite's default host parameter limit is 999; two parameters per record keep
# every chunk well below it regardless of the build.
_LOOKUP_CHUNK = 400


class SyncService:
    def __init__(self, database: Database) -> None:
        self.database = database

    def push(self, workspace_id: str, records: list[SyncRecordInput]) -> SyncPushResult:
        accepted = 0
        conflicts: list[SyncRecord] = []
        with self.database.connection() as connection:
            connection.execute("BEGIN IMMEDIATE")
            # One lookup per batch instead of a SELECT per record. The map is
            # updated after every write so a duplicate later in the same batch
            # compares against the row this batch just stored, exactly as the
            # sequential statements did.
            existing = _load_existing(connection, workspace_id, records)
            clock = connection.execute("SELECT revision FROM sync_clock WHERE singleton=1").fetchone()
            revision = clock[0] if clock is not None else 0
            for record in records:
                row = existing.get((record.namespace, record.record_id))
                if row is not None and row["version"] > record.version:
                    conflicts.append(_sync_record(row))
                    continue
                payload_json = json_text(record.payload)
                if row is not None and row["version"] == record.version:
                    if row["payload_json"] != payload_json or bool(row["deleted"]) != record.deleted:
                        conflicts.append(_sync_record(row))
                    else:
                        # Retrying an accepted write must not move the cursor or
                        # rewrite its original client timestamp.
                        accepted += 1
                    continue
                revision += 1
                connection.execute(
                    """
                    INSERT INTO sync_records(
                      workspace_id,namespace,record_id,payload_json,version,deleted,updated_at,revision
                    ) VALUES(?,?,?,?,?,?,?,?)
                    ON CONFLICT(workspace_id,namespace,record_id) DO UPDATE SET
                      payload_json=excluded.payload_json, version=excluded.version,
                      deleted=excluded.deleted, updated_at=excluded.updated_at, revision=excluded.revision
                    """,
                    (
                        workspace_id,
                        record.namespace,
                        record.record_id,
                        payload_json,
                        record.version,
                        int(record.deleted),
                        record.updated_at,
                        revision,
                    ),
                )
                existing[(record.namespace, record.record_id)] = {
                    "workspace_id": workspace_id,
                    "namespace": record.namespace,
                    "record_id": record.record_id,
                    "payload_json": payload_json,
                    "version": record.version,
                    "deleted": int(record.deleted),
                    "updated_at": record.updated_at,
                    "revision": revision,
                }
                accepted += 1
            connection.execute(
                "INSERT INTO sync_clock(singleton,revision) VALUES(1,?) "
                "ON CONFLICT(singleton) DO UPDATE SET revision=excluded.revision",
                (revision,),
            )
        return SyncPushResult(accepted=accepted, conflicts=conflicts)

    def pull(
        self,
        workspace_id: str,
        *,
        since: int,
        limit: int,
        cursor: str | None = None,
        namespace: str | None = None,
        record_id: str | None = None,
    ) -> list[SyncRecord]:
        clauses = ["workspace_id=?"]
        args: list[object] = [workspace_id]
        if cursor is None:
            clauses.append("updated_at>?")
            args.append(since)
            order_by = "updated_at, namespace, record_id"
        else:
            clauses.append("revision>?")
            args.append(decode_cursor(cursor, workspace_id))
            order_by = "revision"
        for name, value in (("namespace", namespace), ("record_id", record_id)):
            if value is not None:
                clauses.append(f"{name}=?")
                args.append(value)
        with self.database.connection() as connection:
            rows = connection.execute(
                f"""
                SELECT * FROM sync_records
                WHERE {" AND ".join(clauses)}
                ORDER BY {order_by} LIMIT ?
                """,
                [*args, limit],
            ).fetchall()
        return [_sync_record(row) for row in rows]


def _load_existing(
    connection: sqlite3.Connection, workspace_id: str, records: list[SyncRecordInput]
) -> dict[tuple[str, str], dict[str, object]]:
    keys = list(dict.fromkeys((record.namespace, record.record_id) for record in records))
    found: dict[tuple[str, str], dict[str, object]] = {}
    for start in range(0, len(keys), _LOOKUP_CHUNK):
        chunk = keys[start : start + _LOOKUP_CHUNK]
        cursor = connection.execute(
            "SELECT * FROM sync_records WHERE workspace_id=? "
            f"AND (namespace,record_id) IN (VALUES {','.join('(?,?)' for _ in chunk)})",
            [workspace_id, *(value for key in chunk for value in key)],
        )
        while (row := cursor.fetchone()) is not None:
            found[(row["namespace"], row["record_id"])] = dict(row)
    return found


def _sync_record(row: object) -> SyncRecord:
    return SyncRecord(
        workspace_id=row["workspace_id"],
        namespace=row["namespace"],
        record_id=row["record_id"],
        payload=parse_json(row["payload_json"]),
        version=row["version"],
        deleted=bool(row["deleted"]),
        updated_at=row["updated_at"],
        revision=row["revision"],
        cursor=encode_cursor(row["workspace_id"], row["revision"]),
    )
