"""Validated listing filters and public team-job collection."""
from typing import Literal

from pydantic import BaseModel, ConfigDict

from app.schemas.retrieval import JobStatusResponse


JobStatusFilter = Literal[
    'pending', 'running', 'completed', 'failed', 'cancelled',
]
ScanTypeFilter = Literal['zap']


class JobListResponse(BaseModel):
    model_config = ConfigDict(extra='forbid')

    items: list[JobStatusResponse]
    next_cursor: None = None
