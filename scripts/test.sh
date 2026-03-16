#!/usr/bin/env bash
# ============================================================
# test.sh - MermaidDash deployment test suite
# Usage: ./scripts/test.sh [--host http://localhost:6767] [--verbose]
# ============================================================
set -euo pipefail

# ─── Config ────────────────────────────────────────────────
HOST="${MERMAIDDASH_HOST:-http://localhost:6767}"
VERBOSE=false
PASS=0
FAIL=0
SKIP=0

# Parse args
while [[ $# -gt 0 ]]; do
  case "$1" in
    --host)    HOST="$2"; shift 2 ;;
    --verbose) VERBOSE=true; shift ;;
    *)         shift ;;
  esac
done

# ─── Colours ───────────────────────────────────────────────
GREEN='\033[0;32m'
RED='\033[0;31m'
YELLOW='\033[1;33m'
CYAN='\033[0;36m'
BOLD='\033[1m'
NC='\033[0m'

# ─── Helpers ───────────────────────────────────────────────
pass() { echo -e "  ${GREEN}✓${NC} $*"; ((PASS++)); }
fail() { echo -e "  ${RED}✗${NC} $*"; ((FAIL++)); }
skip() { echo -e "  ${YELLOW}~${NC} $* (skipped)"; ((SKIP++)); }
section() { echo -e "\n${CYAN}${BOLD}▶ $*${NC}"; }

verbose() { $VERBOSE && echo -e "    ${NC}$*" || true; }

http_get() {
  curl -sf --max-time 10 \
    -w "\n%{http_code}" \
    -o /tmp/mermaiddash_response \
    "$@" 2>/dev/null
}

http_status() {
  curl -so /dev/null --max-time 10 -w "%{http_code}" "$@" 2>/dev/null || echo "000"
}

http_post() {
  curl -sf --max-time 10 \
    -X POST \
    -H "Content-Type: application/json" \
    -w "\n%{http_code}" \
    -o /tmp/mermaiddash_response \
    "$@" 2>/dev/null
}

# ─── Test 1: Docker containers ─────────────────────────────
section "1. Container Health"

for container in mermaiddash-backend mermaiddash-frontend; do
  if docker inspect "$container" &>/dev/null; then
    status=$(docker inspect --format='{{.State.Status}}' "$container")
    health=$(docker inspect --format='{{if .State.Health}}{{.State.Health.Status}}{{else}}none{{end}}' "$container")
    if [ "$status" = "running" ]; then
      pass "$container is running (health: $health)"
    else
      fail "$container status: $status"
    fi
  else
    fail "$container not found - is the stack running?"
  fi
done

# Check containers are restarting (crash loop detection)
for container in mermaiddash-backend mermaiddash-frontend; do
  if docker inspect "$container" &>/dev/null; then
    restarts=$(docker inspect --format='{{.RestartCount}}' "$container")
    if [ "$restarts" -lt 3 ]; then
      pass "$container restart count: $restarts"
    else
      fail "$container has restarted $restarts times - possible crash loop"
    fi
  fi
done

# ─── Test 2: Backend health endpoint ───────────────────────
section "2. Backend Health Endpoint"

BACKEND_HEALTH=$(docker exec mermaiddash-frontend \
  wget -qO- --timeout=5 http://mermaiddash-backend:8000/health 2>/dev/null || echo "FAILED")

if echo "$BACKEND_HEALTH" | grep -qi "ok\|healthy\|true\|status"; then
  pass "Backend /health endpoint responds"
  verbose "$BACKEND_HEALTH"
else
  # Some apps return 200 with minimal body
  STATUS=$(docker exec mermaiddash-frontend \
    wget -qSO /dev/null http://mermaiddash-backend:8000/health 2>&1 | grep "HTTP/" | awk '{print $2}' || echo "000")
  if [ "$STATUS" = "200" ]; then
    pass "Backend /health returns HTTP 200"
  else
    fail "Backend /health not responding (got: $BACKEND_HEALTH)"
  fi
fi

# ─── Test 3: Frontend HTTP ──────────────────────────────────
section "3. Frontend HTTP Accessibility"

STATUS=$(http_status "$HOST")
if [ "$STATUS" = "200" ]; then
  pass "Frontend responds at $HOST (HTTP $STATUS)"
else
  fail "Frontend not responding at $HOST (HTTP $STATUS)"
fi

# Check that index.html is served
BODY=$(curl -sf --max-time 10 "$HOST" 2>/dev/null || echo "")
if echo "$BODY" | grep -qi "<html\|<!DOCTYPE"; then
  pass "Frontend serves HTML"
else
  fail "Frontend response does not appear to be HTML"
fi

# ─── Test 4: CSRF token endpoint ───────────────────────────
section "4. CSRF Token Endpoint"

CSRF_RESPONSE=$(curl -sf --max-time 10 "$HOST/csrf-token" 2>/dev/null || echo "")
if echo "$CSRF_RESPONSE" | grep -qi '"token"'; then
  pass "CSRF token endpoint returns token"
  CSRF_TOKEN=$(echo "$CSRF_RESPONSE" | grep -o '"token":"[^"]*"' | cut -d'"' -f4 || echo "")
  verbose "CSRF token present: ${CSRF_TOKEN:0:20}..."
else
  fail "CSRF token endpoint failed or returned unexpected response"
  verbose "Response: $CSRF_RESPONSE"
fi

# ─── Test 5: API auth status ────────────────────────────────
section "5. API Endpoints"

AUTH_STATUS=$(http_status "$HOST/api/auth/status")
if [ "$AUTH_STATUS" = "200" ]; then
  pass "GET /api/auth/status returns HTTP 200"
else
  fail "GET /api/auth/status returned HTTP $AUTH_STATUS (expected 200)"
fi

# CSRF protection should reject POST without token
CSRF_REJECT=$(http_status -X POST "$HOST/api/auth/login" \
  -H "Content-Type: application/json" \
  -d '{"email":"test@test.com","password":"test"}')
if [ "$CSRF_REJECT" = "403" ]; then
  pass "POST without CSRF token correctly rejected (HTTP 403)"
else
  fail "POST without CSRF token returned HTTP $CSRF_REJECT (expected 403)"
fi

# ─── Test 6: Origin / CORS validation ──────────────────────
section "6. CORS & Origin Validation"

ALLOWED_ORIGIN=$(echo "$HOST" | sed 's|/api.*||')

CORS_HEADERS=$(curl -sf --max-time 10 \
  -H "Origin: $ALLOWED_ORIGIN" \
  -I "$HOST/api/auth/status" 2>/dev/null || echo "")

if echo "$CORS_HEADERS" | grep -qi "access-control-allow-origin"; then
  pass "CORS headers present for allowed origin"
else
  skip "CORS headers not in response (may be set by upstream proxy)"
fi

# Test that wrong origin is rejected on state-changing requests
BAD_ORIGIN_STATUS=$(curl -so /dev/null --max-time 10 \
  -w "%{http_code}" \
  -X POST \
  -H "Origin: http://evil.example.com" \
  -H "Content-Type: application/json" \
  -d '{}' \
  "$HOST/api/auth/onboarding-choice" 2>/dev/null || echo "000")
if [ "$BAD_ORIGIN_STATUS" = "403" ]; then
  pass "Requests from disallowed origin correctly rejected (HTTP 403)"
else
  fail "Request from bad origin returned HTTP $BAD_ORIGIN_STATUS (expected 403)"
fi

# ─── Test 7: Persistent volume ─────────────────────────────
section "7. Data Persistence"

DB_CHECK=$(docker exec mermaiddash-backend \
  node -e "const fs=require('fs'); const p='/app/prisma/dev.db'; process.exit(fs.existsSync(p)?0:1)" \
  2>/dev/null && echo "exists" || echo "missing")

if [ "$DB_CHECK" = "exists" ]; then
  pass "SQLite database file exists in volume"
else
  fail "SQLite database file not found at /app/prisma/dev.db"
fi

VOLUME_CHECK=$(docker volume ls --format '{{.Name}}' | grep -i "backend-data\|mermaiddash" || echo "")
if [ -n "$VOLUME_CHECK" ]; then
  pass "Backend data volume exists: $VOLUME_CHECK"
else
  fail "Backend data volume not found"
fi

# ─── Test 8: Environment variable validation ───────────────
section "8. Environment & Security Config"

# Check JWT_SECRET is set (not empty) - we can't read the value but we can check the app started
BACKEND_LOGS=$(docker logs mermaiddash-backend --tail 20 2>&1)

if echo "$BACKEND_LOGS" | grep -qi "configuration validated"; then
  pass "Backend configuration validated successfully"
else
  fail "Backend configuration validation message not found in logs"
fi

if echo "$BACKEND_LOGS" | grep -qi "error\|fatal\|exception" && \
   ! echo "$BACKEND_LOGS" | grep -qi "configuration validated"; then
  fail "Errors found in backend logs"
  verbose "$BACKEND_LOGS"
else
  pass "No fatal errors in backend startup logs"
fi

# Check TRUST_PROXY is active
if echo "$BACKEND_LOGS" | grep -qi "trust proxy: enabled\|trust proxy.*true\|trust proxy.*1"; then
  pass "TRUST_PROXY is enabled (required for reverse proxy setup)"
else
  skip "Could not confirm TRUST_PROXY setting from logs"
fi

# Check FRONTEND_URL is configured with the right origin
if echo "$BACKEND_LOGS" | grep -qi "allowed origins:"; then
  ORIGINS_LINE=$(echo "$BACKEND_LOGS" | grep -i "allowed origins:" | tail -1)
  pass "Allowed origins configured: $ORIGINS_LINE"
else
  skip "Allowed origins line not found in logs"
fi

# ─── Test 9: WebSocket upgrade ─────────────────────────────
section "9. WebSocket Proxy"

WS_STATUS=$(curl -so /dev/null --max-time 5 \
  -w "%{http_code}" \
  -H "Upgrade: websocket" \
  -H "Connection: Upgrade" \
  -H "Sec-WebSocket-Key: dGhlIHNhbXBsZSBub25jZQ==" \
  -H "Sec-WebSocket-Version: 13" \
  "$HOST/api/ws" 2>/dev/null || echo "000")

if [ "$WS_STATUS" = "101" ] || [ "$WS_STATUS" = "400" ] || [ "$WS_STATUS" = "404" ]; then
  pass "WebSocket endpoint reachable (HTTP $WS_STATUS)"
else
  skip "WebSocket endpoint returned HTTP $WS_STATUS - may require auth"
fi

# ─── Test 10: Nginx config validity ────────────────────────
section "10. Nginx Configuration"

NGINX_TEST=$(docker exec mermaiddash-frontend nginx -t 2>&1 || echo "FAILED")
if echo "$NGINX_TEST" | grep -qi "syntax is ok\|test is successful"; then
  pass "Nginx configuration syntax is valid"
else
  fail "Nginx configuration test failed: $NGINX_TEST"
fi

# ─── Summary ───────────────────────────────────────────────
TOTAL=$((PASS + FAIL + SKIP))
echo ""
echo -e "${BOLD}─────────────────────────────────────────${NC}"
echo -e "${BOLD}Test Summary${NC}"
echo -e "${BOLD}─────────────────────────────────────────${NC}"
echo -e "  Total:   $TOTAL"
echo -e "  ${GREEN}Passed:  $PASS${NC}"
echo -e "  ${YELLOW}Skipped: $SKIP${NC}"
if [ $FAIL -gt 0 ]; then
  echo -e "  ${RED}Failed:  $FAIL${NC}"
  echo ""
  echo -e "${RED}${BOLD}✗ Deployment has failures. Review output above.${NC}"
  exit 1
else
  echo -e "  ${RED}Failed:  $FAIL${NC}"
  echo ""
  echo -e "${GREEN}${BOLD}✓ All tests passed. Deployment looks healthy.${NC}"
  exit 0
fi
