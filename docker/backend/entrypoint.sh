#!/bin/sh
set -e

# ─── If running as root, fix volume permissions then re-exec as appuser ───────
if [ "$(id -u)" = "0" ]; then
  echo "[entrypoint] Running as root - fixing volume permissions..."
  chown -R appuser:appgroup /app/prisma
  chmod 750 /app/prisma
  echo "[entrypoint] Re-executing as appuser..."
  exec su-exec appuser "$0" "$@"
fi

echo "[entrypoint] Running as $(id -un) (uid=$(id -u))"

# ─── Validate required secrets ────────────────────────────────────────────────
if [ -z "${JWT_SECRET:-}" ]; then
  if [ "${NODE_ENV:-}" = "production" ]; then
    echo "[entrypoint] ERROR: JWT_SECRET must be set in production" >&2
    exit 1
  fi
  echo "[entrypoint] WARNING: JWT_SECRET not set, auto-generating (non-production only)"
fi

if [ -z "${CSRF_SECRET:-}" ]; then
  if [ "${NODE_ENV:-}" = "production" ]; then
    echo "[entrypoint] ERROR: CSRF_SECRET must be set in production" >&2
    exit 1
  fi
  echo "[entrypoint] WARNING: CSRF_SECRET not set, auto-generating (non-production only)"
fi

# ─── Ensure DB directory exists and is writable ───────────────────────────────
DB_PATH=$(echo "${DATABASE_URL:-file:/app/prisma/dev.db}" | sed 's|^file:||')
DB_DIR=$(dirname "$DB_PATH")
echo "[entrypoint] Database path: $DB_PATH"
mkdir -p "$DB_DIR"

if [ ! -w "$DB_DIR" ]; then
  echo "[entrypoint] ERROR: Database directory $DB_DIR is not writable by $(id -un)" >&2
  echo "[entrypoint] Check volume permissions." >&2
  exit 1
fi

# ─── Run Prisma schema sync ───────────────────────────────────────────────────
# Use migrate deploy if migrations exist, otherwise db push for fresh installs
MIGRATIONS_DIR="/app/prisma/migrations"
if [ -d "$MIGRATIONS_DIR" ] && [ "$(ls -A "$MIGRATIONS_DIR" 2>/dev/null)" ]; then
  echo "[entrypoint] Running prisma migrate deploy..."
  npx prisma migrate deploy --schema=/app/prisma/schema.prisma
else
  echo "[entrypoint] No migrations found, running prisma db push..."
  npx prisma db push --schema=/app/prisma/schema.prisma --accept-data-loss
fi

# ─── Start application ────────────────────────────────────────────────────────
echo "[entrypoint] Starting MermaidDash backend..."
exec node dist/index.js