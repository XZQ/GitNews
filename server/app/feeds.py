from __future__ import annotations

import asyncio
import hashlib
import html
import re
import sqlite3
import time
import xml.etree.ElementTree as ET
from dataclasses import dataclass
from datetime import UTC, datetime
from email.utils import parsedate_to_datetime

import httpx

from .db import Database
from .models import NewsItem


@dataclass(frozen=True, slots=True)
class FeedSource:
    id: str
    name: str
    url: str
    category: str


SOURCES = (
    FeedSource("openai_news", "OpenAI News", "https://openai.com/news/rss.xml", "ai-products"),
    FeedSource("huggingface_blog", "Hugging Face Blog", "https://huggingface.co/blog/feed.xml", "tip"),
    FeedSource("google_ai_blog", "Google AI Blog", "https://blog.google/technology/ai/rss/", "industry"),
    FeedSource("arxiv_cs_ai", "arXiv cs.AI", "https://rss.arxiv.org/rss/cs.AI", "paper"),
)
# Rows store the display name; /v1/news/sources advertises the id, so the
# filter must accept the id clients actually see.
_SOURCE_NAME_BY_ID = {source.id: source.name for source in SOURCES}
# Feeds that fall back to the full article body can carry megabytes of HTML.
# Clients show a summary, and 20 items of 32 KiB UTF-8 still fit the 1 MiB push cap.
_MAX_SUMMARY_BYTES = 32 * 1024


class FeedIngestor:
    def __init__(self, database: Database, timeout_seconds: float = 30) -> None:
        self.database = database
        self.timeout_seconds = timeout_seconds

    async def fetch_all(self) -> tuple[list[NewsItem], list[str]]:
        # Sources are independent; fetching them concurrently keeps one slow
        # feed from delaying every other source by the full timeout.
        async with httpx.AsyncClient(timeout=self.timeout_seconds, follow_redirects=True) as client:
            results = await asyncio.gather(*(self._fetch_source(client, source) for source in SOURCES))
        items = [item for source_items, _ in results for item in source_items]
        errors = [error for _, source_errors in results for error in source_errors]
        return _deduplicate(items), errors

    async def _fetch_source(
        self, client: httpx.AsyncClient, source: FeedSource
    ) -> tuple[list[NewsItem], list[str]]:
        try:
            response = await client.get(source.url, headers={"User-Agent": "github-news-server/0.1"})
            response.raise_for_status()
            return parse_feed(response.content, source)[:50], []
        except Exception as error:  # noqa: BLE001 - isolate each external source
            return [], [f"{source.id}:{type(error).__name__}"]

    def persist_in_transaction(self, items: list[NewsItem], connection: sqlite3.Connection) -> list[NewsItem]:
        """Use the caller's write transaction when news and outbox must commit together."""
        if not items:
            return []
        now = int(time.time() * 1000)
        existing = {
            row["id"]
            for row in connection.execute(
                f"SELECT id FROM news_items WHERE id IN ({','.join('?' for _ in items)})",
                [item.id for item in items],
            )
        }
        for item in items:
            content_hash = hashlib.sha256(f"{item.title}\n{item.summary}\n{item.url}".encode()).hexdigest()
            connection.execute(
                """
                INSERT INTO news_items(
                  id,title,summary,source,category,url,published_at,content_hash,updated_at
                ) VALUES(?,?,?,?,?,?,?,?,?)
                ON CONFLICT(id) DO UPDATE SET
                  title=excluded.title, summary=excluded.summary, source=excluded.source,
                  category=excluded.category, url=excluded.url,
                  published_at=excluded.published_at, content_hash=excluded.content_hash,
                  updated_at=excluded.updated_at
                WHERE COALESCE(news_items.content_hash,'')<>excluded.content_hash
                   OR news_items.published_at<>excluded.published_at
                """,
                (
                    item.id,
                    item.title,
                    item.summary,
                    item.source,
                    item.category,
                    item.url,
                    item.published_at,
                    content_hash,
                    now,
                ),
            )
        return [item for item in items if item.id not in existing]

    def list_items(self, *, limit: int, source: str | None, since: int | None) -> list[NewsItem]:
        clauses: list[str] = []
        args: list[object] = []
        if source:
            clauses.append("source = ?")
            args.append(_SOURCE_NAME_BY_ID.get(source, source))
        if since is not None:
            clauses.append("published_at >= ?")
            args.append(since)
        where = f"WHERE {' AND '.join(clauses)}" if clauses else ""
        with self.database.connection() as connection:
            rows = connection.execute(
                f"SELECT id,title,summary,source,category,url,published_at FROM news_items "
                f"{where} ORDER BY published_at DESC LIMIT ?",
                [*args, limit],
            ).fetchall()
        return [NewsItem(**dict(row)) for row in rows]


def parse_feed(payload: bytes, source: FeedSource) -> list[NewsItem]:
    root = ET.fromstring(payload)
    nodes = root.findall(".//item")
    atom = False
    if not nodes:
        atom = True
        nodes = [node for node in root.iter() if _local_name(node.tag) == "entry"]
    return [_parse_node(node, source, atom=atom) for node in nodes]


def _parse_node(node: ET.Element, source: FeedSource, *, atom: bool) -> NewsItem:
    values = {_local_name(child.tag): child for child in node}
    title = _text(values.get("title")) or "Untitled"
    # Atom entries often carry only <content>; RSS falls back from <description>
    # to content:encoded. Without these the item would be stored without text.
    summary = _clean(
        _text(values.get("summary"))
        or _text(values.get("description"))
        or _text(values.get("content"))
        or _text(values.get("encoded"))
    )
    url = _entry_url(node, atom=atom)
    published = _text(values.get("published")) or _text(values.get("updated")) or _text(values.get("pubDate"))
    published_at = _parse_time(published)
    stable = url or f"{title}:{published_at}"
    item_id = hashlib.sha256(f"{source.id}:{stable}".encode()).hexdigest()[:32]
    return NewsItem(
        id=item_id,
        title=html.unescape(title.strip()),
        summary=_truncate_utf8(summary, _MAX_SUMMARY_BYTES),
        source=source.name,
        category=source.category,
        url=url.strip(),
        published_at=published_at,
    )


def _entry_url(node: ET.Element, *, atom: bool) -> str:
    links = [child for child in node if _local_name(child.tag) == "link"]
    if not atom:
        # RSS 2.0 keeps the article URL as the text of <link>. A feed may also
        # repeat it as <atom:link rel="alternate" .../> (href only); other
        # atom:link relations (self, hub) must never become the URL.
        for link in links:
            text = _text(link)
            if text:
                return text
    # Atom: only rel="alternate", or a link without rel, is the page a person
    # would open; rel="replies"/"enclosure"/"self" point somewhere else.
    for link in links:
        if (link.get("rel") or "alternate").lower() == "alternate":
            href = (link.get("href") or "").strip()
            if href:
                return href
    return ""


def _local_name(tag: str) -> str:
    return tag.rsplit("}", 1)[-1]


def _text(node: ET.Element | None) -> str:
    return "" if node is None else "".join(node.itertext()).strip()


def _clean(value: str) -> str:
    return re.sub(r"\s+", " ", re.sub(r"<[^>]+>", " ", html.unescape(value))).strip()


def _truncate_utf8(value: str, limit: int) -> str:
    encoded = value.encode("utf-8")
    if len(encoded) <= limit:
        return value
    return encoded[:limit].decode("utf-8", "ignore")


def _parse_time(value: str) -> int:
    if not value:
        return 0
    try:
        parsed = parsedate_to_datetime(value)
    except (TypeError, ValueError):
        parsed = None
    if parsed is None:
        try:
            parsed = datetime.fromisoformat(value.replace("Z", "+00:00"))
        except (AttributeError, TypeError, ValueError):
            # 缺少或无法解析的发布时间不能用"当前时间"顶替:那会把旧文章
            # 顶到 /v1/news 最前,并被 since 增量反复当作新文章返回。
            return 0
    if parsed.tzinfo is None:
        parsed = parsed.replace(tzinfo=UTC)
    return int(parsed.timestamp() * 1000)


def _deduplicate(items: list[NewsItem]) -> list[NewsItem]:
    by_id = {item.id: item for item in items}
    return sorted(by_id.values(), key=lambda item: item.published_at, reverse=True)
