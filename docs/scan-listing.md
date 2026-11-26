# Team scan listing — US-010.1

`GET /scan` lists jobs belonging to the selected authorized team. Any member of
that team can see its jobs, including jobs submitted by teammates. The endpoint
reads stored state; it does not start scans or change jobs.

## Authentication and team selection

Send an OIDC bearer access token. The existing verified team-membership mapping
selects the team automatically for a caller with one membership. A caller with
multiple memberships must send `X-Team-ID` naming one of those teams. A query
parameter cannot override the verified team context.

```sh
curl 'http://localhost:8000/scan?status=completed&scan_type=zap' \
  -H "Authorization: Bearer $ACCESS_TOKEN" \
  -H 'X-Team-ID: team-alpha'
```

Use the token-acquisition steps in [local development](local-development.md).

## Optional filters

| Query parameter | Accepted values | Omitted behavior |
| --- | --- | --- |
| `status` | `pending`, `running`, `completed`, `failed`, `cancelled` | Include every stored status |
| `scan_type` | `zap` | Include every stored scan type |

Both filters apply together when supplied. Unsupported and empty filter values
return HTTP 422. A `cancelled` filter reads stored cancellation state; it does not
implement the cancellation operation. Only ZAP is exposed as a supported scanner.

## Response and errors

HTTP 200 returns `items`, an array of the public job objects documented in the
[retrieval contract](retrieval-contract.md), and `next_cursor`, currently always
`null`. Each item includes identity, status, UTC lifecycle timestamps, nullable
severity counts, safe failure information, and cancellation metadata. Internal
ownership, target parameters, dispatch details and worker claims are omitted.

An empty collection is:

```json
{"items": [], "next_cursor": null}
```

| Status | Meaning |
| --- | --- |
| 401 | Missing, expired or invalid bearer authentication |
| 403 | Missing or unauthorized team context |
| 422 | Unsupported filter value |
| 503 | Database access or stored-response validation failed |

The 503 body is `{"detail": "Job listing is temporarily unavailable"}`. It does
not disclose SQL, connection details or invalid stored data. Existing lifecycle
validation and safe error normalization are reused for each item.

## Current limit and follow-ups

US-010.1 returns **all matching jobs**, ordered by descending `created_at`, then
descending `job_id`. There is no `limit` or cursor parameter yet, and large team
histories can produce large responses. `next_cursor: null` means this response
contains the complete matching collection for this implementation.

Bounded pages and opaque continuation cursors belong to US-010.2. Pagination
boundary and cursor-isolation checks belong to US-010.3. This story implements
the team/filter portions of FR-029, FR-033 and AC-019; it does not establish full
paginated acceptance. No deployment or running-container replacement is implied.

## Implementation and verification

The route resolves verified context and validates query values, then calls
`list_team_jobs` in the [Repository](design-pattern/repository.md). The query
always includes the selected team and adds optional filters. The route validates
public responses before closing its read session.

`tests/integration/test_job_listing.py` checks the production OpenAPI contract and
uses signed fixture JWTs with real migrated PostgreSQL schemas to check filters,
shared team access, team isolation, denied callers and safe failures. Stored
lifecycle fixtures do not execute scanners. See the [test guide](../tests/README.md)
for focused and regression commands.
