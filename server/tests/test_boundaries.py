from app.models import IngestResult
from app.runtime import _MAX_INGEST_RUNS


def test_lone_surrogates_are_rejected_as_422_not_500(client, auth_headers):
    # JSON accepts escaped lone surrogates but the client library cannot even
    # encode them, so the payload goes on the wire as raw bytes. SQLite would
    # refuse them at write time, which used to surface as a 500.
    json_headers = {**auth_headers, "Content-Type": "application/json"}
    record = (
        b'{"records":[{"namespace":"ab\\ud800","record_id":"r1",'
        b'"payload":{"nested":["ok",{"bad":"\\udfff"}]},"version":1,"updated_at":1}]}'
    )
    assert client.post("/v1/sync/push", headers=json_headers, content=record).status_code == 422
    event = b'{"event_type":"news.created","payload":{"title":"a\\ud800b"}}'
    assert client.post("/v1/push/events", headers=json_headers, content=event).status_code == 422


def test_ingestion_history_keeps_only_the_most_recent_runs(client):
    ingestion = client.app.state.ingestion
    for index in range(_MAX_INGEST_RUNS + 3):
        ingestion._record_run(IngestResult(run_id=f"run-{index}", status="ok", item_count=0), started=index)
    with client.app.state.database.connection() as connection:
        rows = connection.execute("SELECT id,started_at FROM ingest_runs ORDER BY started_at").fetchall()
    assert len(rows) == _MAX_INGEST_RUNS
    assert rows[0]["started_at"] == 3
