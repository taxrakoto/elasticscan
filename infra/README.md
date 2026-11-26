# AWS deployment architectures

ElasticScan has two planned AWS deployment options. Both reuse the FastAPI
application, scanner adapters, PostgreSQL schema, Alembic migrations, and SNS/SQS
delivery contracts. They differ in identity provider, authentication boundary,
and compute platform.

**Status:** this document describes the intended architectures, not an existing
deployment. `aws/` currently contains a placeholder. Infrastructure definitions,
production authentication integration, and deployment acceptance remain to be
implemented. Treat the options as separate environments unless a shared-service
design is explicitly agreed; do not point both deployments at one database or
queue by default.

## Architecture comparison

| Responsibility | Option 1: Keycloak and ECS on EC2 | Option 2: Cognito and EKS |
| --- | --- | --- |
| User accounts and login | Production Keycloak | Amazon Cognito user pool |
| Identity compute | Dedicated Keycloak ECS service | Managed by Cognito |
| Identity database | Separate RDS PostgreSQL database for Keycloak | Managed by Cognito |
| Public API entry point | Application Load Balancer (ALB) | API Gateway HTTP API |
| FastAPI compute | ECS service on EC2 ASG capacity | EKS Deployment |
| Token authentication | FastAPI validates Keycloak access tokens | API Gateway JWT authorizer validates Cognito access tokens |
| Team and job authorization | FastAPI | FastAPI |
| Job database | RDS PostgreSQL | RDS PostgreSQL |
| Messaging | SNS, SQS, and dead-letter queue | SNS, SQS, and dead-letter queue |
| Migration execution | Single standalone ECS task with VPC access | Single Kubernetes Job |

## Option 1: Keycloak, ALB, and ECS on EC2

ECS manages the containers and service deployments. EC2 Auto Scaling Groups
(ASGs), connected through ECS capacity providers, supply the cluster's compute
capacity. This option retains EC2 hosts while moving application lifecycle
management to ECS.

```mermaid
flowchart TD
    Client[Client] -->|HTTPS: login or bearer access token| ALB[Public ALB]
    subgraph ECS[ECS cluster on EC2 ASG capacity]
        Keycloak[Dedicated Keycloak ECS service]
        API[FastAPI ECS service]
        Dispatcher[Separate dispatcher ECS service]
        Workers[Separate ZAP worker ECS service]
    end
    ALB -->|auth.example.com: Keycloak target group| Keycloak
    ALB -->|api.example.com: API target group| API
    Keycloak --> IdentityDB[(RDS PostgreSQL: Keycloak database)]
    API --> Jobs[(RDS PostgreSQL: jobs and dispatch intents)]
    Dispatcher --> Jobs
    Dispatcher --> SNS[SNS topic]
    SNS --> SQS[SQS scan queue]
    SQS --> Workers
    SQS -->|Redrive policy| DLQ[Dead-letter queue]
    Workers --> Jobs
    Workers --> Egress[Controlled outbound access to authorized targets]
```

- Place the public ALB across public subnets and ECS container instances and
  tasks in private subnets spanning at least two Availability Zones. Use
  hostname routing and separate target groups for `api.example.com` and
  `auth.example.com`. Use `awsvpc` task networking with `ip` target groups and
  restrict application HTTP ingress to the ALB security group.
- Use an EC2 launch template with an ECS-optimized AMI and configure instances
  to join the cluster. Associate each ASG capacity provider with the cluster
  and select it through service capacity provider strategies. Enable managed
  capacity scaling and instance draining; plan host updates separately from
  application releases.
- Define separate ECS task definitions and services for FastAPI, Keycloak,
  the dispatcher, and scanner workers. Pin container images from ECR to
  immutable versions or digests. Start Uvicorn on port 8000 through the API
  task definition; deploy application changes through ECS service updates.
- Scale API task count independently from worker concurrency and dispatcher
  replicas. Capacity provider scaling adjusts the underlying EC2 host count
  to fit scheduled tasks. Validate dispatcher coordination before enabling
  multiple dispatcher tasks. Use a separate ASG capacity provider for scanner
  workers to isolate their host capacity and outbound access from API and
  identity workloads.
- Configure HTTPS on the public API and Keycloak endpoints. Configure the API's
  trusted issuer, audience, signing algorithms, and JWKS endpoint for Keycloak.
  Configure Keycloak's public hostname and trusted proxy headers for the ALB,
  and configure reachable readiness checks and a startup health-check grace
  period for each load-balanced ECS service.
- FastAPI validates bearer tokens and resolves team context from trusted
  membership claims before performing team-scoped job operations. Validate JWTs
  locally using cached Keycloak public keys; normal API requests do not require
  a Keycloak round trip.
- Run Keycloak as its own ECS service with an immutable Keycloak image. Scale
  and deploy it independently from FastAPI; its task count is independent of
  the number of API tasks or EC2 hosts.
- For the initial portfolio deployment, use a Keycloak service desired count
  of one. ECS replaces a failed task and the ASG replaces a failed host, but
  authentication can be unavailable during replacement, startup, or maintenance.
  This is not a highly available deployment.
- When authentication availability is required, run at least two Keycloak tasks
  placed on separate EC2 hosts across Availability Zones, with enough capacity
  for replacement tasks, and use an appropriately available database, such as
  RDS Multi-AZ. Configure Keycloak clustering, node discovery, and restricted
  node-to-node networking; sharing a database alone does not configure a
  working cluster.
- Persist Keycloak users, credentials, and configuration in a separate RDS
  PostgreSQL database with dedicated credentials, so task or host replacement
  preserves identity data. Keep it private and backed up. The local Compose
  `start-dev` / `dev-mem` configuration is not a production deployment.
- Provide private-subnet connectivity to ECR, ECS, logging, secrets, and messaging
  services through the required VPC endpoints or controlled NAT egress. Scanner
  internet egress requires its own enforceable destination restrictions.

## Option 2: Cognito, API Gateway, and EKS

```mermaid
flowchart TD
    Client[Client] -->|Login| Cognito[Cognito user pool]
    Client -->|HTTPS and bearer access token| Gateway[API Gateway HTTP API]
    Gateway --> Authorizer[Cognito JWT authorizer and route scopes]
    Authorizer --> Link[VPC Link]
    Link --> ALB[Internal ALB]
    ALB --> API[FastAPI pods on EKS]
    API --> Jobs[(RDS PostgreSQL: jobs and dispatch intents)]
    Dispatcher[Dispatcher workload on EKS] --> Jobs
    Dispatcher --> SNS[SNS topic]
    SNS --> SQS[SQS scan queue]
    SQS --> Workers[ZAP worker workload on EKS]
    SQS -->|Redrive policy| DLQ[Dead-letter queue]
    Workers --> Jobs
    Workers --> Egress[Controlled outbound access to authorized targets]
```

- Cognito manages users, login, and token issuance. Use an appropriate client
  login flow, such as authorization code with PKCE for a browser application.
- Configure an HTTP API JWT authorizer with the Cognito user-pool issuer and
  allowed audience/client IDs. Require access-token scopes on protected routes,
  for example `elasticscan/scan.read` and `elasticscan/scan.write`.
- API Gateway validates token signatures, issuer, lifetime, audience/client ID,
  and route scopes. Cognito's signing-key endpoint must be reachable by it.
- Connect API Gateway through a VPC Link to an internal ALB. Use the AWS Load
  Balancer Controller and Kubernetes Service/Ingress resources to route to
  FastAPI pods. Map the request path so a Gateway stage prefix does not break
  application routes.
- Run the API, dispatcher, and workers as separate Kubernetes workloads. Scale
  API pods independently from worker pods; node capacity must accommodate both.
  Isolate scanner workloads and constrain their permissions and outbound access.

### Gateway-owned authentication and backend authorization

In this option, API Gateway owns request authentication. FastAPI still owns
team membership checks, team selection, and job ownership enforcement.

The proposed backend identity contract is:

1. API Gateway overwrites a dedicated header, such as `X-Authenticated-Subject`,
   with the authenticated Cognito `sub` from authorizer context. Every protected
   route must use the JWT authorizer and this integration mapping.
2. FastAPI requires the mapped subject and looks up administrator-controlled
   memberships in an application membership table. `X-Team-ID` remains only a
   selector among those memberships; it grants no access by itself.
3. Restrict the internal ALB to the VPC Link and restrict backend ingress to the
   ALB path. No public or alternate application route may bypass this boundary.
   A header name alone is not proof of authentication.
4. Test forged and duplicate identity headers, missing authorizers, missing
   subjects, direct backend access, and cross-team access before enabling this
   authentication mode. Fail closed on missing or invalid identity context.

This contract is **not implemented**. The current
[`app/core/auth.py`](../app/core/auth.py) validates JWTs inside FastAPI and
[`app/core/team.py`](../app/core/team.py) expects a signed `team_ids` array.
The gateway option requires an explicit identity dependency and membership
storage, while preserving the existing Keycloak mode for option 1. Select the
mode through trusted deployment configuration, not request headers.

Cognito does not automatically issue the existing Keycloak `team_ids` claim.
Its ordinary access tokens can identify the client through `client_id` rather
than `aud`; the current validator requires `aud`. Changing issuer settings alone
does not complete the migration. Existing Keycloak subject identifiers also need
an explicit mapping if user/job data is migrated to Cognito.

## Container images and runtime configuration

Prefer one shared production API image for both options. ECS tasks and EKS
pods can run the same image; the platform does not require a different Dockerfile.

The current [`docker/api/Dockerfile`](../docker/api/Dockerfile) includes local
Keycloak realm files and developer scripts. A production image may omit these
files while retaining the application, locked dependencies, `alembic.ini`, and
`migrations/`. Local Compose can retain a development image or build target.
Using Keycloak in option 1 does not require packaging its realm in the API image;
identity-provider bootstrap is a separate responsibility.

- Publish API and worker images to ECR and deploy immutable versions or digests.
- Inject environment-specific configuration and secrets at runtime. Do not bake
  `.env`, credentials, or tokens into images or infrastructure source.
- Use workload-specific ECS task roles in option 1 and workload-specific IAM
  roles in option 2 for application AWS service access. Keep ECS container
  instance roles and task execution roles separate from application task roles;
  grant each only the permissions required for its purpose. Do not deploy
  LocalStack's dummy AWS credentials.
- Use real SNS/SQS resource identifiers and remove local endpoint overrides.
- Keep RDS private; use verified TLS, restricted database roles, managed secrets,
  encryption, backups, and a tested restoration procedure.

## Database migrations

Keep Alembic revisions under version control and package them with the release.
The same release image can start the API or run a migration by overriding its
command:

```sh
python -m alembic upgrade head
```

For option 1, run this in one standalone ECS task with private RDS access. Wait
for the task to stop and verify a zero exit code before updating ECS services.
For option 2, run it in one Kubernetes Job and wait for success before updating
the application.
Serialize migration jobs per database; the Alembic version table is not a lock
against concurrent migration runners.

Do not run migrations during image builds, API startup, ECS service startup, or EC2 host startup.
Only the migration job receives schema-change credentials. Test upgrades in
staging, keep changes compatible with existing API/dispatcher/worker versions,
and separate large backfills from short schema changes. Stop the rollout if the
migration fails. Do not automatically downgrade production data.

See [Database migrations](../docs/database-migrations.md) for the current schema
and Alembic workflow.

## Proposed infrastructure organization

The following directories are proposed; this README does not create or implement
them. Infrastructure tooling and environment naming remain to be selected.

```text
infra/
├── README.md
└── aws/
    ├── modules/                 # Reusable networking, RDS, messaging, IAM
    ├── keycloak-ecs/            # Option 1 deployment configuration
    └── cognito-eks/             # Option 2 deployment configuration
```

Keep ECS task definitions with the ECS deployment configuration. Keep Kubernetes
workload manifests or charts in a dedicated deployment directory
and reference them from the EKS deployment configuration. Keep environment state,
credentials, and generated secrets out of Git.

## Required before deployment acceptance

- Implement infrastructure and the selected authentication integration.
- Complete scanner redirect, DNS-change, and enforceable egress restrictions;
  neither ALB nor API Gateway provides scanner destination isolation.
- Add readiness checks, logs, metrics, alerts, rate controls, and recovery runbooks.
- Verify an authorized end-to-end scan, team isolation, migration rollout,
  worker failure recovery, and backup restoration in the selected environment.
- Agree region, capacity, availability targets, retention, recovery objectives,
  budget, and operational ownership.

See [scanner scope limitations](../docs/scanner-scope.md),
[worker delivery](../docs/worker-delivery.md), and
[requirements](../docs/requirements.md) for existing acceptance boundaries.

## AWS references

- [ECS EC2 ASG capacity providers](https://docs.aws.amazon.com/AmazonECS/latest/developerguide/asg-capacity-providers.html)
- [ECS Application Load Balancer integration](https://docs.aws.amazon.com/AmazonECS/latest/developerguide/alb.html)
- [ECS IAM roles](https://docs.aws.amazon.com/AmazonECS/latest/developerguide/security-iam-roles.html)

- [HTTP API JWT authorizers](https://docs.aws.amazon.com/apigateway/latest/developerguide/http-api-jwt-authorizer.html)
- [HTTP API private integrations](https://docs.aws.amazon.com/apigateway/latest/developerguide/http-api-develop-integrations-private.html)
- [HTTP API parameter mapping](https://docs.aws.amazon.com/apigateway/latest/developerguide/http-api-parameter-mapping.html)
- [Cognito access tokens](https://docs.aws.amazon.com/cognito/latest/developerguide/amazon-cognito-user-pools-using-the-access-token.html)
