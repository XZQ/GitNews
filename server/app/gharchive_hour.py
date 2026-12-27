"""Validate real calendar hours while preserving GH Archive's filename format."""

import re
from datetime import datetime

# Legacy databases stored GH Archive's unpadded filename hour (2026-01-02-3).
# Every hour comparison goes through this expression so those rows remain
# readable without rewriting their keys; db.py indexes the same expression.
NORMALIZED_HOUR_SQL = "substr(hour,1,11) || printf('%02d',CAST(substr(hour,12) AS INTEGER))"


def normalize_hour(value: str) -> str:
    if not re.fullmatch(r"\d{4}-\d{2}-\d{2}-\d{1,2}", value):
        raise ValueError("invalid GH Archive hour")
    try:
        year, month, day, hour = map(int, value.split("-"))
        datetime(year, month, day, hour)
    except ValueError:
        raise ValueError("invalid GH Archive hour") from None
    return f"{year:04}-{month:02}-{day:02}-{hour:02}"


def archive_filename_hour(value: str) -> str:
    normalized = normalize_hour(value)
    return f"{normalized[:10]}-{int(normalized[11:])}"
