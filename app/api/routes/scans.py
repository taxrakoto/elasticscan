"""Authenticated scan submission and team-scoped retrieval."""
from typing import Annotated
from uuid import UUID

from fastapi import APIRouter, Depends, HTTPException, Query
from pydantic import ValidationError
from sqlalchemy.exc import SQLAlchemyError
from sqlalchemy.orm import Session, sessionmaker

from app.api.dependencies import get_session_factory
from app.api.docs.submission import (
    SUBMISSION_DESCRIPTION,
    SUBMISSION_RESPONSES,
    SUBMISSION_SUMMARY,
)
from app.core.target_policy import require_allowed_submission
from app.core.team import TeamContext, require_team_context
from app.repositories.jobs import find_team_job, list_team_jobs
from app.schemas.listing import (
    JobListResponse, JobStatusFilter, ScanTypeFilter,
)
from app.schemas import ZapSubmission
from app.schemas.retrieval import JobStatusResponse
from app.schemas.submission import ScanAcceptance
from app.services.acceptance import accept_scan


router = APIRouter(tags=['scans'])


@router.post(
    '/scan',
    summary=SUBMISSION_SUMMARY,
    description=SUBMISSION_DESCRIPTION,
    status_code=202,
    response_model=ScanAcceptance,
    responses=SUBMISSION_RESPONSES,
)
def submit_scan(
    submission: Annotated[
        ZapSubmission, Depends(require_allowed_submission),
    ],
    context: Annotated[TeamContext, Depends(require_team_context)],
    sessions: Annotated[
        sessionmaker[Session], Depends(get_session_factory),
    ],
) -> ScanAcceptance:
    try:
        accepted = accept_scan(
            sessions,
            submission=submission,
            context=context,
        )
    except SQLAlchemyError:
        raise HTTPException(
            status_code=503,
            detail='Durable acceptance could not be confirmed',
        ) from None

    return ScanAcceptance.model_validate(accepted)


@router.get(
    '/scan',
    summary='List jobs for the selected authorized team',
    description=(
        'Optionally filter by status and scan_type. Returns all matching '
        'jobs newest first, using the public retrieval representation. '
        'Pagination is not implemented yet; next_cursor is always null.'
    ),
    response_model=JobListResponse,
    responses={
        401: {'description': 'Missing or invalid bearer authentication'},
        403: {'description': 'Missing or unauthorized team context'},
        503: {'description': 'Job listing is temporarily unavailable'},
    },
)
def list_scans(
    context: Annotated[TeamContext, Depends(require_team_context)],
    sessions: Annotated[
        sessionmaker[Session], Depends(get_session_factory),
    ],
    status: Annotated[JobStatusFilter | None, Query()] = None,
    scan_type: Annotated[ScanTypeFilter | None, Query()] = None,
) -> JobListResponse:
    try:
        with sessions() as session:
            jobs = list_team_jobs(
                session,
                context=context,
                status=status,
                scan_type=scan_type,
            )
            return JobListResponse(
                items=[
                    JobStatusResponse.model_validate(job)
                    for job in jobs
                ],
            )
    except (SQLAlchemyError, ValidationError):
        raise HTTPException(
            status_code=503,
            detail='Job listing is temporarily unavailable',
        ) from None


@router.get(
    '/scan/{job_id}',
    summary='Retrieve a team job and its persisted lifecycle details',
    description=(
        'Return UTC timestamps and nullable result, safe error, and '
        'cancellation metadata. Cancelled responses describe stored '
        'state; cancellation execution is implemented separately.'
    ),
    response_model=JobStatusResponse,
    responses={
        401: {'description': 'Missing or invalid bearer authentication'},
        403: {'description': 'Missing or unauthorized team context'},
        404: {'description': 'Job not found'},
        503: {'description': 'Job retrieval is temporarily unavailable'},
    },
)
def retrieve_scan(
    job_id: UUID,
    context: Annotated[TeamContext, Depends(require_team_context)],
    sessions: Annotated[
        sessionmaker[Session], Depends(get_session_factory),
    ],
) -> JobStatusResponse:
    try:
        with sessions() as session:
            job = find_team_job(
                session,
                job_id=job_id,
                context=context,
            )
            if job is None:
                raise HTTPException(
                    status_code=404,
                    detail='Job not found',
                )
            return JobStatusResponse.model_validate(job)
    except (SQLAlchemyError, ValidationError):
        raise HTTPException(
            status_code=503,
            detail='Job retrieval is temporarily unavailable',
        ) from None
