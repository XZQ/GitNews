from fastapi import APIRouter, Depends, HTTPException, Query

from ..auth import RequestContext, require_context
from ..deps import gharchive
from ..gharchive_hour import normalize_hour
from ..gharchive_service import GhArchivePayloadTooLargeError, GhArchiveService, GhArchiveUpstreamError
from ..models import GhArchiveIngestRequest, GhArchiveTrend

router = APIRouter(prefix="/v1/gharchive", tags=["gharchive"])


@router.post("/ingest")
async def ingest_hour(
    value: GhArchiveIngestRequest,
    _: RequestContext = Depends(require_context),
    service: GhArchiveService = Depends(gharchive),
) -> dict[str, object]:
    try:
        count = await service.download_and_ingest(value.hour)
    except GhArchivePayloadTooLargeError as error:
        raise HTTPException(status_code=413, detail=str(error)) from error
    except GhArchiveUpstreamError as error:
        # A missing hour is the caller's mistake; an upstream outage is ours to
        # report as a gateway failure rather than an unhandled 500.
        raise HTTPException(status_code=error.status_code, detail=error.detail) from error
    return {"hour": value.hour, "events": count}


@router.get("/trends", response_model=list[GhArchiveTrend])
def trends(
    since_hour: str = Query(pattern=r"^\d{4}-\d{2}-\d{2}-\d{1,2}$"),
    event_type: str | None = None,
    limit: int = Query(default=100, ge=1, le=1000),
    _: RequestContext = Depends(require_context),
    service: GhArchiveService = Depends(gharchive),
) -> list[GhArchiveTrend]:
    try:
        normalized = normalize_hour(since_hour)
    except ValueError as error:
        raise HTTPException(status_code=422, detail=str(error)) from error
    return service.trends(since_hour=normalized, event_type=event_type, limit=limit)
