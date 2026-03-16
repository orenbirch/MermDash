# MermaidDash Deployment Test Plan

## Overview

This document describes the full test plan for the MermaidDash self-hosted stack.
Automated tests are in `scripts/test.sh`. Manual verification steps are described below.

---

## Pre-Deployment Checklist

Before running `docker compose up -d`, verify:

- [ ] `.env` exists (copied from `.env.example`)
- [ ] `JWT_SECRET` is set and >= 32 characters (`openssl rand -hex 32`)
- [ ] `CSRF_SECRET` is set and >= 32 characters (`openssl rand -hex 32`)
- [ ] `FRONTEND_URL` matches the URL your browser uses (including port if not 80/443)
- [ ] `TRUST_PROXY=1` if behind nginx or any reverse proxy
- [ ] Docker Engine >= 24.x and Docker Compose v2 installed
- [ ] Ports are not already in use: `ss -tlnp | grep 6767`

---

## Test Execution

### Automated Tests

```bash
# Run full test suite (stack must already be running)
./scripts/test.sh

# Test against a custom host (e.g. SSH tunnel)
./scripts/test.sh --host http://localhost:11111

# Verbose output
./scripts/test.sh --verbose
```

### Manual Tests

Run after automated tests pass.

---

## Test Cases

### TC-01: Container Startup
**Automated:** Yes
| Step | Expected Result |
|------|----------------|
| `docker compose up -d` | Both containers start without error |
| `docker ps` | Both containers show `Up` status |
| Backend healthcheck | Status shows `healthy` within 60s |
| Frontend healthcheck | Status shows `healthy` within 30s |
| Restart count | Both containers show 0 restarts |

**Failure actions:**
- Check logs: `docker logs mermaiddash-backend`
- Confirm `.env` has all required variables
- Confirm port 6767 is free on the host

---

### TC-02: Backend Health
**Automated:** Yes
| Step | Expected Result |
|------|----------------|
| `GET /health` on backend port 8000 | HTTP 200 |
| Backend startup logs | Contains "Configuration validated successfully" |
| Backend startup logs | Contains "Server running on port 8000" |
| Backend startup logs | Contains "Allowed origins: [...]" with correct URL |

---

### TC-03: Frontend Accessibility
**Automated:** Yes
| Step | Expected Result |
|------|----------------|
| `GET http://localhost:6767` | HTTP 200 with HTML body |
| Load in browser | MermaidDash UI renders without JS console errors |
| SPA routing: `GET /some-page` | Still returns index.html (not 404) |
| Static assets | CSS, JS load with HTTP 200 |

---

### TC-04: CSRF Protection
**Automated:** Yes
| Step | Expected Result |
|------|----------------|
| `GET /csrf-token` | HTTP 200 with `{"token":"...","header":"..."}` |
| `POST /api/auth/login` without CSRF header | HTTP 403 "Origin not allowed" or "CSRF token missing" |
| `POST /api/auth/login` with valid CSRF token and correct Origin | HTTP 200 or 401 (not 403) |

**Manual verification:**
1. Open browser DevTools → Network tab
2. Load the app at `FRONTEND_URL`
3. Attempt to log in
4. Confirm no 403 errors appear on the login request

---

### TC-05: Origin Validation
**Automated:** Yes
| Step | Expected Result |
|------|----------------|
| POST from `FRONTEND_URL` origin | Accepted (no 403) |
| POST from `http://evil.example.com` | HTTP 403 "Origin not allowed" |

**Why this matters:** This is the bug we debugged - the backend must see the correct
origin header matching `FRONTEND_URL` in your `.env`.

---

### TC-06: Authentication Flow (Manual)
| Step | Expected Result |
|------|----------------|
| Open app for first time | Onboarding/setup screen appears |
| Create first admin account | Redirected to dashboard |
| Log out | Returns to login screen |
| Log in with credentials | Returns to dashboard |
| Generate API key in Settings | API key displayed and copyable |

---

### TC-07: Diagram Operations (Manual)
| Step | Expected Result |
|------|----------------|
| Create new diagram | Editor opens with default Mermaid content |
| Type a class diagram | Live preview renders the diagram |
| Save diagram | Diagram appears in dashboard |
| Refresh browser | Diagram still present (persistence check) |
| Create collection | Collection visible in sidebar |
| Move diagram to collection | Diagram appears under collection |
| Export diagram | Mermaid source is downloadable |

---

### TC-08: Data Persistence
**Automated:** Yes (volume check)
| Step | Expected Result |
|------|----------------|
| `docker volume ls` | `mermaiddash_backend-data` volume exists |
| SQLite file check | `/app/prisma/dev.db` exists in backend container |
| `docker compose down && docker compose up -d` | Previously created diagrams still present |

**Manual restart test:**
```bash
docker compose down
docker compose up -d
# Log back in and confirm diagrams are intact
```

---

### TC-09: Reverse Proxy Compatibility (Manual)
**Prerequisites:** nginx proxy configured upstream.

| Step | Expected Result |
|------|----------------|
| `TRUST_PROXY=1` in `.env` | Backend log shows "trust proxy: enabled" |
| `FRONTEND_URL` set to proxied URL | Backend log shows correct allowed origin |
| Access via proxy URL | App loads, no CSRF errors |
| POST login via proxy | No 403 errors |

---

### TC-10: SSH Tunnel Compatibility (Manual)
If accessing via SSH tunnel on a non-standard port:

```bash
# On remote server
ssh -N -R 11111:localhost:6767 user@remote-host &
```

| Step | Expected Result |
|------|----------------|
| `FRONTEND_URL=http://localhost:11111` in `.env` | Both origins in allowed list |
| Backend log | Shows `Allowed origins: ['http://localhost:6767', 'http://localhost:11111']` |
| Access via `http://localhost:11111` | App loads, auth works |

---

## Regression Tests (After Upgrades)

Run these after pulling a new version:

```bash
# Pull and rebuild
docker compose build --no-cache
docker compose up -d

# Run automated tests
./scripts/test.sh

# Confirm DB migrations applied cleanly
docker logs mermaiddash-backend | grep -i "migrat"

# Confirm no data loss
# Log in and verify diagrams are intact
```

---

## Known Issues & Workarounds

| Issue | Cause | Fix |
|-------|-------|-----|
| "Origin not allowed" on login | `FRONTEND_URL` doesn't match browser URL | Set `FRONTEND_URL` to the exact URL used in the browser address bar |
| Backend won't start in production | `JWT_SECRET` or `CSRF_SECRET` missing | Set both in `.env` using `openssl rand -hex 32` |
| CSS/JS 404 after proxy | nginx proxy strips paths | Ensure proxy passes full path and sets correct headers |
| Diagrams lost after `down` | Volume not mounted | Confirm `backend-data` volume is in `docker volume ls` |

---

## Useful Diagnostic Commands

```bash
# View live backend logs
docker logs mermaiddash-backend -f

# Check allowed origins configured
docker logs mermaiddash-backend | grep -i "allowed origins"

# Check what env vars backend sees
docker exec mermaiddash-backend env | grep -v SECRET | sort

# Inspect volume
docker volume inspect mermaiddash_backend-data

# Test CSRF token manually
curl -s http://localhost:6767/csrf-token | python3 -m json.tool

# Test auth status
curl -s http://localhost:6767/api/auth/status | python3 -m json.tool

# Check nginx config inside container
docker exec mermaiddash-frontend nginx -t
```
