from app.db import Database
from app.feeds import FeedSource, parse_feed
from app.models import PushEventInput
from conftest import persist_news

SOURCE = FeedSource("example", "Example", "https://example.com/feed", "industry")


def test_rss_atom_link_does_not_shadow_the_article_url():
    # <atom:link rel="self"> shares the local name "link" and comes last; the
    # article URL must still win over the feed's own address.
    payload = b"""
    <rss xmlns:atom="http://www.w3.org/2005/Atom"><channel><item>
      <title>Release</title>
      <link>https://example.com/release</link>
      <atom:link href="https://example.com/feed.xml" rel="self"/>
    </item></channel></rss>
    """
    assert [item.url for item in parse_feed(payload, SOURCE)] == ["https://example.com/release"]


def test_atom_entry_prefers_the_alternate_link_and_falls_back_to_content():
    payload = b"""
    <feed xmlns="http://www.w3.org/2005/Atom"><entry>
      <title>Model card</title>
      <link rel="replies" href="https://example.com/model/replies"/>
      <link rel="enclosure" href="https://example.com/model.pdf"/>
      <link rel="alternate" href="https://example.com/model"/>
      <content type="html">&lt;p&gt;Full body&lt;/p&gt;</content>
    </entry></feed>
    """
    items = parse_feed(payload, SOURCE)
    assert [item.url for item in items] == ["https://example.com/model"]
    assert [item.summary for item in items] == ["Full body"]


def test_content_encoded_fills_missing_rss_descriptions():
    payload = b"""
    <rss xmlns:content="http://purl.org/rss/1.0/modules/content/"><channel><item>
      <title>Post</title>
      <link>https://example.com/post</link>
      <content:encoded><![CDATA[<p>Body only here</p>]]></content:encoded>
    </item></channel></rss>
    """
    assert [item.summary for item in parse_feed(payload, SOURCE)] == ["Body only here"]


def test_summary_is_capped_and_unchanged_articles_are_not_rewritten(settings):
    body = "x" * (32 * 1024 * 2)
    payload = f"""
    <rss><channel><item>
      <title>Long post</title>
      <link>https://example.com/long</link>
      <description><![CDATA[{body}]]></description>
    </item></channel></rss>
    """.encode()
    database = Database(settings.database_path)
    database.initialize()
    items = parse_feed(payload, SOURCE)
    assert len(items[0].summary) == 32 * 1024

    assert len(persist_news(database, items)) == 1
    with database.connection() as connection:
        first = dict(connection.execute("SELECT * FROM news_items").fetchone())
    # Every ingestion cycle re-offers the same articles; unchanged rows must
    # keep their updated_at instead of being rewritten each time.
    assert persist_news(database, items) == []
    with database.connection() as connection:
        assert dict(connection.execute("SELECT * FROM news_items").fetchone()) == first

    changed = [items[0].model_copy(update={"summary": "Edited summary"})]
    assert persist_news(database, changed) == []
    with database.connection() as connection:
        row = dict(connection.execute("SELECT * FROM news_items").fetchone())
    assert row["summary"] == "Edited summary"
    assert row["content_hash"] != first["content_hash"]


def test_multibyte_summary_respects_utf8_byte_cap_for_push_batch():
    body = "中" * (32 * 1024)
    entries = "\n".join(
        f"<item><title>Post {i}</title><link>https://example.com/{i}</link>"
        f"<description><![CDATA[{body}]]></description></item>"
        for i in range(20)
    )
    items = parse_feed(f"<rss><channel>{entries}</channel></rss>".encode(), SOURCE)
    assert len(items) == 20
    assert all(len(item.summary.encode("utf-8")) <= 32 * 1024 for item in items)
    event = PushEventInput(
        event_type="news.items.created",
        payload={"count": len(items), "items": [item.model_dump() for item in items]},
    )
    assert event.payload["count"] == 20
