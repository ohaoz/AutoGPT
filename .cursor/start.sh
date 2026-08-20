#!/usr/bin/env bash
# Per-boot startup for the AutoGPT Platform: bring up PostgreSQL and reconcile
# database migrations. The long-running services (agent server + builder) are
# launched from the `terminals` entries in environment.json.
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
export PATH="$HOME/.local/bin:$PATH"

echo "==> Starting PostgreSQL"
sudo service postgresql start

echo "==> Applying database migrations (idempotent)"
cd "$REPO_ROOT/rnd/autogpt_server"
[ -f .env ] || cp .env.example .env
poetry run prisma migrate deploy --schema=postgres/schema.prisma

echo "==> Start complete"
