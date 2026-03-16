# ─────────────────────────────────────────────
# Stage 1: Clone source and install dependencies
# ─────────────────────────────────────────────
FROM node:20-alpine AS builder

ARG REPO_URL=https://github.com/langtind/MermaidDash.git
ARG REPO_BRANCH=main

RUN apk add --no-cache git

# Clone only the backend subdirectory via sparse checkout
WORKDIR /src
RUN git clone \
    --depth=1 \
    --branch=${REPO_BRANCH} \
    --filter=blob:none \
    --sparse \
    ${REPO_URL} . \
  && git sparse-checkout set backend

WORKDIR /src/backend

# Install all deps (including devDeps needed for build)
RUN npm ci

# Generate Prisma client and compile TypeScript
RUN npx prisma generate \
  && npm run build

# Prune to production deps only
RUN npm prune --production

# ─────────────────────────────────────────────
# Stage 2: Lean production image
# ─────────────────────────────────────────────
FROM node:20-alpine AS production

# su-exec allows the entrypoint to drop from root -> appuser after fixing perms
RUN apk add --no-cache dumb-init su-exec \
  && addgroup -S appgroup \
  && adduser -S appuser -G appgroup

WORKDIR /app

# Copy built artefacts and production node_modules
COPY --from=builder /src/backend/dist         ./dist
COPY --from=builder /src/backend/node_modules ./node_modules
COPY --from=builder /src/backend/prisma       ./prisma
COPY --from=builder /src/backend/package.json ./package.json

# Copy entrypoint - owned by root, executable
COPY entrypoint.sh /entrypoint.sh
RUN chmod +x /entrypoint.sh

# /app/prisma is a volume mount point - pre-create with correct ownership
RUN chown -R appuser:appgroup /app

VOLUME ["/app/prisma"]

EXPOSE 8000

# Run as root so entrypoint can fix volume permissions, then drops to appuser
USER root

ENTRYPOINT ["/usr/bin/dumb-init", "--", "/entrypoint.sh"]