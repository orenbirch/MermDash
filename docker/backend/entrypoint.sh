#!/bin/sh
set -e

echo "[entrypoint] Resolving secrets..."

# Resolve JWT_SECRET - fail fast if missing in production
if [ -z "$JWT_SECRET" ]; then
  if [ "$NODE_ENV" = "production" ]; then
    echo "[entrypoint] ERROR: JWT_SECRET must be set in production" >&2
    exit 1
  fi
  echo "[entrypoint] WARNING: JWT_SECRET not set, auto-generating (non-production only)"
fi

# Resolve CSRF_SECRET
if [ -z "$CSRF_SECRET" ]; then
  if [ "$NODE_ENV" = "production" ]; then
    echo "[entrypoint] ERROR: CSRF_SECRET must be set in production" >&2
    exit 1
  fi
  echo "[entrypoint] WARNING: CSRF_SECRET not set, auto-generating (non-production only)"
fi

echo "[entrypoint] Ensuring database directory permissions..."
DB_DIR=$(dirname "$(echo "$DATABASE_URL" | sed 's|file:||')")
mkdir -p "$DB_DIR" 2>/dev/null || true

echo "[entrypoint] Running database migrations..."
npx prisma migrate deploy --schema=/app/prisma/schema.prisma

echo "[entrypoint] Starting MermaidDash backend..."
exec node dist/index.js
