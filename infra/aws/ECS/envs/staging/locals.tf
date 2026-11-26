locals {
  name = "elasticscan-staging"
  tags = { Project = "ElasticScan", Environment = "staging", ManagedBy = "Terraform" }

  availability_zones = slice(sort(data.aws_availability_zones.available.names), 0, 2)

  # Reviewed defaults from the repository .env.example, not a dotenv parser.
  # Staging-specific endpoints and identifiers must come from app_parameters.
  env_example_defaults = {
    POSTGRES_DB                      = "elasticscan"
    POSTGRES_USER                    = "elasticscan"
    KC_BOOTSTRAP_ADMIN_USERNAME      = "admin"
    AWS_DEFAULT_REGION               = var.aws_region
    OIDC_AUDIENCE                    = "elasticscan-api"
    OIDC_ALGORITHMS                  = "RS256"
    OIDC_TEAM_CLAIM                  = "team_ids"
    TARGET_ALLOWED_ORIGINS           = "[]"
    ZAP_CRAWL_MINUTES                = "1"
    ZAP_TOTAL_TIMEOUT_SECONDS        = "900"
    WORKER_LEASE_SECONDS             = "60"
    WORKER_HEARTBEAT_SECONDS         = "15"
    WORKER_VISIBILITY_SECONDS        = "90"
    WORKER_RECOVERY_INTERVAL_SECONDS = "5"
    WORKER_RECOVERY_BATCH_SIZE       = "10"
    WORKER_RETRY_MAX_ATTEMPTS        = "3"
    WORKER_RETRY_BASE_DELAY_SECONDS  = "2"
    SQS_MAX_RECEIVE_COUNT            = "3"
    PGPORT                           = "5432"
  }

  # Match app/db/session.py; these aliases reference the same stored values.
  database_environment_aliases = {
    POSTGRES_DB       = "PGDATABASE"
    POSTGRES_USER     = "PGUSER"
    POSTGRES_PASSWORD = "PGPASSWORD"
  }
}
