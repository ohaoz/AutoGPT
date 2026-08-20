#!/usr/bin/env bash
# Idempotent bootstrap for the AutoGPT Platform (rnd/autogpt_server + rnd/autogpt_builder).
# Safe to re-run: installs system deps only when missing, refreshes project deps,
# initializes PostgreSQL, and applies database migrations.
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$REPO_ROOT"

export PATH="$HOME/.local/bin:$PATH"
export DEBIAN_FRONTEND=noninteractive

echo "==> Ensuring system dependencies"
sudo apt-get update -y
sudo apt-get install -y --no-install-recommends \
  build-essential curl ca-certificates software-properties-common \
  postgresql postgresql-contrib

# Python 3.11 (matches rnd/autogpt_server/Dockerfile).
if ! command -v python3.11 >/dev/null 2>&1; then
  sudo add-apt-repository -y ppa:deadsnakes/ppa
  sudo apt-get update -y
  sudo apt-get install -y python3.11 python3.11-venv python3.11-dev
fi

# Node.js 22 for the Next.js builder frontend.
if ! command -v node >/dev/null 2>&1; then
  curl -fsSL https://deb.nodesource.com/setup_22.x | sudo -E bash -
  sudo apt-get install -y nodejs
fi

# Poetry for the Python backend.
if ! command -v poetry >/dev/null 2>&1; then
  curl -sSL https://install.python-poetry.org | python3 -
fi
poetry config virtualenvs.in-project true

echo "==> Starting PostgreSQL"
sudo service postgresql start

echo "==> Creating database role and database (idempotent)"
sudo -u postgres psql -v ON_ERROR_STOP=1 <<'SQL'
DO $$ BEGIN
  IF NOT EXISTS (SELECT FROM pg_roles WHERE rolname = 'agpt_user') THEN
    CREATE ROLE agpt_user LOGIN PASSWORD 'pass123';
  END IF;
END $$;
ALTER ROLE agpt_user CREATEDB;
SELECT 'CREATE DATABASE agpt_local OWNER agpt_user'
  WHERE NOT EXISTS (SELECT FROM pg_database WHERE datname = 'agpt_local')\gexec
GRANT ALL PRIVILEGES ON DATABASE agpt_local TO agpt_user;
SQL

echo "==> Backend: environment + dependencies (rnd/autogpt_server)"
cd "$REPO_ROOT/rnd/autogpt_server"
[ -f .env ] || cp .env.example .env
poetry env use python3.11
poetry install
poetry run prisma generate --schema=postgres/schema.prisma
poetry run prisma migrate deploy --schema=postgres/schema.prisma

echo "==> Frontend: environment + dependencies (rnd/autogpt_builder)"
cd "$REPO_ROOT/rnd/autogpt_builder"
[ -f .env ] || cp .env.example .env
# Use yarn with the committed lockfile (matches autogpt_builder/Dockerfile) so the
# platform-specific lockfile entries are not rewritten.
corepack enable >/dev/null 2>&1 || true
corepack prepare yarn@1.22.22 --activate
yarn install --frozen-lockfile

echo "==> Install complete"
