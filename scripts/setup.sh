#!/usr/bin/env bash
# ============================================================
# setup.sh - First-time setup for MermaidDash stack
# Usage: ./scripts/setup.sh
# ============================================================
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"

GREEN='\033[0;32m'
YELLOW='\033[1;33m'
RED='\033[0;31m'
NC='\033[0m'

info()    { echo -e "${GREEN}[setup]${NC} $*"; }
warn()    { echo -e "${YELLOW}[setup]${NC} $*"; }
error()   { echo -e "${RED}[setup]${NC} $*" >&2; }

# ─── Check prerequisites ───────────────────────────────────
info "Checking prerequisites..."

for cmd in docker git openssl; do
  if ! command -v "$cmd" &>/dev/null; then
    error "Required command not found: $cmd"
    exit 1
  fi
done

# Check Docker Compose v2
if ! docker compose version &>/dev/null; then
  error "Docker Compose v2 is required. Please upgrade Docker."
  exit 1
fi

info "All prerequisites satisfied."

# ─── Create .env from example ──────────────────────────────
cd "$ROOT_DIR"

if [ -f ".env" ]; then
  warn ".env already exists, skipping generation."
else
  info "Generating .env from .env.example..."
  cp .env.example .env

  # Auto-generate secrets
  JWT_SECRET=$(openssl rand -hex 32)
  CSRF_SECRET=$(openssl rand -hex 32)

  sed -i "s|^JWT_SECRET=.*|JWT_SECRET=${JWT_SECRET}|" .env
  sed -i "s|^CSRF_SECRET=.*|CSRF_SECRET=${CSRF_SECRET}|" .env

  info "Secrets auto-generated and written to .env"
  warn "Review .env and set FRONTEND_URL to match how you access the app."
fi

# ─── Validate required vars ────────────────────────────────
info "Validating required environment variables..."
source .env

MISSING=()
[ -z "${JWT_SECRET:-}" ]  && MISSING+=("JWT_SECRET")
[ -z "${CSRF_SECRET:-}" ] && MISSING+=("CSRF_SECRET")
[ -z "${FRONTEND_URL:-}" ] && MISSING+=("FRONTEND_URL")

if [ ${#MISSING[@]} -gt 0 ]; then
  error "Missing required variables in .env: ${MISSING[*]}"
  error "Edit .env and re-run this script."
  exit 1
fi

# Warn if secrets look like placeholders
for VAR in JWT_SECRET CSRF_SECRET; do
  VAL="${!VAR}"
  if [ ${#VAL} -lt 32 ]; then
    warn "$VAR appears too short (< 32 chars). Use: openssl rand -hex 32"
  fi
done

info "Environment validation passed."

# ─── Done ──────────────────────────────────────────────────
echo ""
info "Setup complete! Next steps:"
echo "  1. Review and edit .env if needed (especially FRONTEND_URL)"
echo "  2. Build the images:  docker compose build"
echo "  3. Start the stack:   docker compose up -d"
echo "  4. Run tests:         ./scripts/test.sh"
echo ""
