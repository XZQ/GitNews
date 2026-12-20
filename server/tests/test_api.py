from app.models import IngestResult


def test_health_is_public_and_protected_routes_require_token(client, auth_headers):
    health = client.get("/health")
    assert health.status_code == 200
    assert health.json()["database"]["ok"] is True
    # The unauthenticated health payload must not leak the filesystem layout.
    assert "path" not in health.json()["database"]
    assert client.get("/v1/news").status_code == 401
    assert client.get("/v1/news", headers=auth_headers).status_code == 200


def test_wrong_and_non_ascii_tokens_are_401_not_500(client, auth_headers):
    wrong = {**auth_headers, "Authorization": "Bearer not-the-secret"}
    assert client.get("/v1/news", headers=wrong).status_code == 401
    # compare_digest on non-ASCII str raises TypeError; headers arrive decoded
    # latin-1, so raw high bytes must still produce a clean 401, not a 500.
    non_ascii = {**auth_headers, "Authorization": b"Bearer s\xe9cret-t\xf6k\xe9n"}
    assert client.get("/v1/news", headers=non_ascii).status_code == 401


def test_sync_and_push_payloads_are_size_limited(client, auth_headers):
    huge = {"blob": "x" * (64 * 1024)}
    record = {
        "namespace": "preferences",
        "record_id": "huge",
        "payload": huge,
        "version": 1,
        "updated_at": 1000,
    }
    assert client.post("/v1/sync/push", headers=auth_headers, json={"records": [record]}).status_code == 422
    event = {"event_type": "news.created", "payload": {"blob": "x" * (1024 * 1024)}}
    assert client.post("/v1/push/events", headers=auth_headers, json=event).status_code == 422


def test_sync_rejects_nan_and_out_of_range_integers_as_422_not_500(client, auth_headers):
    # The stdlib parser accepts NaN/Infinity tokens and arbitrary-size integers;
    # either one would poison a stored row (JSONResponse cannot render NaN) or
    # raise OverflowError at the SQLite bind, turning every later read into a 500.
    json_headers = {**auth_headers, "Content-Type": "application/json"}
    nan_body = (
        '{"records":[{"namespace":"preferences","record_id":"nan",'
        '"payload":{"x":NaN},"version":1,"updated_at":1}]}'
    )
    assert client.post("/v1/sync/push", headers=json_headers, content=nan_body).status_code == 422
    overflowing = {
        "records": [
            {"namespace": "preferences", "record_id": "big", "payload": {}, "version": 2**63, "updated_at": 1}
        ]
    }
    assert client.post("/v1/sync/push", headers=auth_headers, json=overflowing).status_code == 422
    assert client.get("/v1/sync/pull", headers=auth_headers, params={"since": 2**63}).status_code == 422
    assert client.get("/v1/news", headers=auth_headers, params={"since": 2**63}).status_code == 422


def test_webhook_subscription_rejects_private_targets(client, auth_headers):
    subscription = {"id": "hook-1", "kind": "webhook", "endpoint": "http://169.254.169.254/meta-data/"}
    denied = client.put("/v1/push/subscriptions/hook-1", headers=auth_headers, json=subscription)
    assert denied.status_code == 400
    assert "public address" in denied.json()["detail"]


def test_webhook_subscription_rejects_malformed_url_as_400_not_500(client, auth_headers):
    subscription = {"id": "hook-1", "kind": "webhook", "endpoint": "http://[::1"}
    denied = client.put("/v1/push/subscriptions/hook-1", headers=auth_headers, json=subscription)
    assert denied.status_code == 400
    assert "valid URL" in denied.json()["detail"]


def test_subscribe_response_does_not_echo_the_secret(client, auth_headers):
    subscription = {
        "id": "hook-1",
        "kind": "webhook",
        "endpoint": "https://example.com/hook",
        "secret": "s3cret",
    }
    created = client.put("/v1/push/subscriptions/hook-1", headers=auth_headers, json=subscription)
    assert created.status_code == 200
    assert created.json()["id"] == "hook-1"
    assert "secret" not in created.json()
    assert "s3cret" not in created.text


def test_outbox_exposes_failed_dead_letters(client, auth_headers, gateway_event):
    event_id = gateway_event.event_id
    with client.app.state.database.connection() as connection:
        connection.execute("UPDATE push_outbox SET status='failed' WHERE id=?", (event_id,))
    failed = client.get("/v1/push/outbox?status=failed", headers=auth_headers)
    assert failed.status_code == 200
    assert failed.json()[0]["id"] == event_id
    # A dead letter cannot be acknowledged back into delivered.
    assert client.post(f"/v1/push/outbox/{event_id}/ack", headers=auth_headers).json() == {
        "acknowledged": False
    }


def test_sync_push_pull_and_conflict(client, auth_headers):
    record = {
        "namespace": "preferences",
        "record_id": "theme",
        "payload": {"mode": "dark"},
        "version": 2,
        "updated_at": 1000,
    }
    pushed = client.post("/v1/sync/push", headers=auth_headers, json={"records": [record]})
    assert pushed.status_code == 200
    assert pushed.json() == {"accepted": 1, "conflicts": []}

    stale = {**record, "version": 1, "payload": {"mode": "light"}, "updated_at": 1001}
    conflict = client.post("/v1/sync/push", headers=auth_headers, json={"records": [stale]})
    assert conflict.json()["accepted"] == 0
    assert conflict.json()["conflicts"][0]["payload"] == {"mode": "dark"}

    pulled = client.get("/v1/sync/pull?since=0", headers=auth_headers)
    assert pulled.status_code == 200
    assert pulled.json()[0]["record_id"] == "theme"


def test_collaboration_members_and_annotations(client, auth_headers):
    member = {"member_id": "alice", "display_name": "Alice", "role": "editor"}
    response = client.put("/v1/collaboration/members/alice", headers=auth_headers, json=member)
    assert response.status_code == 200
    assert client.get("/v1/collaboration/members", headers=auth_headers).json()[0]["role"] == "editor"

    annotation = {
        "id": "note-1",
        "item_id": "news-1",
        "author_id": "alice",
        "body": "Worth tracking",
        "version": 1,
        "updated_at": 2000,
    }
    response = client.put(
        "/v1/collaboration/annotations/note-1",
        headers=auth_headers,
        json=annotation,
    )
    assert response.status_code == 200
    notes = client.get("/v1/collaboration/annotations/news-1", headers=auth_headers).json()
    assert notes[0]["body"] == "Worth tracking"


def test_push_bridge_outbox_and_ack(client, auth_headers, gateway_event):
    outbox = client.get("/v1/push/outbox", headers=auth_headers).json()
    assert outbox[0]["id"] == gateway_event.event_id
    assert outbox[0]["payload"] == {"item_id": "news-1"}
    assert client.post(f"/v1/push/outbox/{gateway_event.event_id}/ack", headers=auth_headers).json() == {
        "acknowledged": True
    }


def test_manual_ingestion_endpoint_requires_auth_and_reports_the_run(client, auth_headers, monkeypatch):
    assert client.post("/v1/ingest/run").status_code == 401
    result = IngestResult(run_id="run-1", status="ok", item_count=3)

    async def run_feeds():
        return result

    monkeypatch.setattr(client.app.state.ingestion, "run_feeds", run_feeds)
    response = client.post("/v1/ingest/run", headers=auth_headers)
    assert response.status_code == 200
    assert response.json() == result.model_dump()


def test_push_subscription_cannot_be_hijacked_across_workspaces(client, auth_headers):
    subscription = {"id": "shared-id", "kind": "fcm", "endpoint": "token-a"}
    created = client.put("/v1/push/subscriptions/shared-id", headers=auth_headers, json=subscription)
    assert created.status_code == 200

    other_headers = {**auth_headers, "X-Workspace-ID": "workspace-b"}
    takeover = {"id": "shared-id", "kind": "fcm", "endpoint": "token-b"}
    denied = client.put("/v1/push/subscriptions/shared-id", headers=other_headers, json=takeover)
    assert denied.status_code == 409

    event = {"event_type": "news.created", "payload": {"item_id": "n1"}}
    assert client.post("/v1/push/events", headers=auth_headers, json=event).json() == {"enqueued": 1}
    outbox = client.get("/v1/push/outbox", headers=auth_headers).json()
    # 原工作区的订阅端点未被篡改。
    assert outbox[0]["endpoint"] == "token-a"
