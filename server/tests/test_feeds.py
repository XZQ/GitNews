from app.db import Database
from app.feeds import SOURCES, FeedIngestor, FeedSource, parse_feed
from conftest import persist_news


def test_parse_rss_and_persist_deduplicates(settings):
    source = FeedSource("example", "Example", "https://example.com/feed", "industry")
    payload = b"""
    <rss><channel><item>
      <title>AI release</title>
      <description><![CDATA[<p>Important update</p>]]></description>
      <link>https://example.com/release</link>
      <pubDate>Wed, 16 Jul 2026 01:00:00 GMT</pubDate>
    </item></channel></rss>
    """
    items = parse_feed(payload, source)
    assert len(items) == 1
    assert items[0].summary == "Important update"

    database = Database(settings.database_path)
    database.initialize()
    ingestor = FeedIngestor(database)
    assert len(persist_news(database, items)) == 1
    assert persist_news(database, items) == []
    assert ingestor.list_items(limit=10, source="Example", since=None)[0].title == "AI release"


def test_source_filter_accepts_the_advertised_source_id_or_name(settings):
    source = SOURCES[0]
    payload = b"<rss><channel><item><title>A</title><link>https://example.com/a</link></item></channel></rss>"
    database = Database(settings.database_path)
    database.initialize()
    ingestor = FeedIngestor(database)
    assert len(persist_news(database, parse_feed(payload, source))) == 1
    # Rows store the display name while /v1/news/sources advertises the id;
    # filtering by that id previously returned nothing.
    by_id = ingestor.list_items(limit=10, source=source.id, since=None)
    assert [item.source for item in by_id] == [source.name]
    assert ingestor.list_items(limit=10, source=source.name, since=None)
    assert ingestor.list_items(limit=10, source=SOURCES[1].id, since=None) == []


def test_missing_or_invalid_published_time_is_not_treated_as_now():
    source = FeedSource("example", "Example", "https://example.com/feed", "industry")
    payload = b"""
    <rss><channel>
      <item>
        <title>Undated item</title>
        <description>old article without a date</description>
        <link>https://example.com/undated</link>
      </item>
      <item>
        <title>Invalid date item</title>
        <description>old article with an unparseable date</description>
        <link>https://example.com/invalid-date</link>
        <pubDate>not-a-date</pubDate>
      </item>
    </channel></rss>
    """
    items = parse_feed(payload, source)
    assert len(items) == 2
    assert {item.published_at for item in items} == {0}
