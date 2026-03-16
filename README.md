# MermaidDash Docker Stack

Self-hosted [MermaidDash](https://github.com/langtind/MermaidDash) built from source.
Designed to sit behind an nginx reverse proxy that handles SSL.

## Stack Layout

```
mermaiddash-stack/
├── docker-compose.yml          # Main compose file
├── .env.example                # All config options documented
├── .env                        # Your config (git-ignored)
├── TEST_PLAN.md                # Full test plan
├── docker/
│   ├── backend/
│   │   ├── Dockerfile          # Clones + builds backend from GitHub
│   │   └── entrypoint.sh       # Handles migrations + startup
│   └── frontend/
│       ├── Dockerfile          # Clones + builds frontend, serves via nginx
│       └── nginx.conf          # Proxies /api to backend, SPA fallback
└── scripts/
    ├── setup.sh                # First-time setup, auto-generates secrets
    └── test.sh                 # Automated deployment test suite
```

## Quick Start

```bash
# 1. Run setup (creates .env with auto-generated secrets)
./scripts/setup.sh

# 2. Edit .env - set FRONTEND_URL to your actual access URL
#    e.g. https://mermaiddash.example.com  (behind nginx with SSL)
#    or   http://localhost:6767            (direct local access)
nano .env

# 3. Build images from latest source
docker compose build

# 4. Start
docker compose up -d

# 5. Verify
./scripts/test.sh
```

## Nginx Reverse Proxy

This stack exposes the frontend on `LISTEN_PORT` (default: 6767).
Your upstream nginx proxy should:

1. Terminate SSL
2. Forward to `http://localhost:6767`
3. Pass the standard proxy headers

Minimal upstream nginx config:

```nginx
server {
    listen 443 ssl;
    server_name mermaiddash.example.com;

    # ... your SSL cert config ...

    location / {
        proxy_pass         http://localhost:6767;
        proxy_http_version 1.1;
        proxy_set_header   Upgrade           $http_upgrade;
        proxy_set_header   Connection        "upgrade";
        proxy_set_header   Host              $host;
        proxy_set_header   X-Real-IP         $remote_addr;
        proxy_set_header   X-Forwarded-For   $proxy_add_x_forwarded_for;
        proxy_set_header   X-Forwarded-Proto $scheme;
    }
}
```

Then set in `.env`:
```
FRONTEND_URL=https://mermaiddash.example.com
TRUST_PROXY=1
```

## SSH Tunnel Access

If accessing via SSH tunnel (e.g. port 11111 → localhost:6767):

```
FRONTEND_URL=http://localhost:6767,http://localhost:11111
TRUST_PROXY=1
```

## Upgrading

Rebuild from latest source:

```bash
docker compose build --no-cache
docker compose up -d
./scripts/test.sh
```

## Environment Variables

See `.env.example` for the full documented list.

| Variable | Required | Description |
|----------|----------|-------------|
| `JWT_SECRET` | Yes | Min 32 chars. `openssl rand -hex 32` |
| `CSRF_SECRET` | Yes | Min 32 chars. `openssl rand -hex 32` |
| `FRONTEND_URL` | Yes | Browser-facing URL (sets allowed CSRF origins) |
| `TRUST_PROXY` | Yes (proxy) | Set to `1` when behind nginx |
| `AUTH_MODE` | No | `local` (default), `hybrid`, `oidc_enforced` |
| `LISTEN_PORT` | No | Host port for frontend (default: 6767) |
