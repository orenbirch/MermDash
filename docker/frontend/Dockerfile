# ─────────────────────────────────────────────
# Stage 1: Clone source and build frontend
# ─────────────────────────────────────────────
FROM node:20-alpine AS builder

ARG REPO_URL=https://github.com/langtind/MermaidDash.git
ARG REPO_BRANCH=main

RUN apk add --no-cache git

# Sparse clone - frontend directory only
WORKDIR /src
RUN git clone \
    --depth=1 \
    --branch=${REPO_BRANCH} \
    --filter=blob:none \
    --sparse \
    ${REPO_URL} . \
  && git sparse-checkout set frontend

WORKDIR /src/frontend

# Patch tsconfig to disable noUnusedLocals - works around upstream source bugs
# where declared-but-unused variables cause tsc -b to fail (e.g. 'contentWidth'
# in useCanvasInteraction.ts). This only affects the build step, not runtime.
RUN npm ci \
  && node -e " \
    const fs = require('fs'); \
    const files = ['tsconfig.json', 'tsconfig.app.json']; \
    files.forEach(f => { \
      if (!fs.existsSync(f)) return; \
      const cfg = JSON.parse(fs.readFileSync(f, 'utf8')); \
      cfg.compilerOptions = cfg.compilerOptions || {}; \
      cfg.compilerOptions.noUnusedLocals = false; \
      cfg.compilerOptions.noUnusedParameters = false; \
      fs.writeFileSync(f, JSON.stringify(cfg, null, 2)); \
      console.log('Patched', f); \
    }); \
  " \
  && npm run build

# ─────────────────────────────────────────────
# Stage 2: Serve with nginx
# ─────────────────────────────────────────────
FROM nginx:1.27-alpine AS production

# Remove default nginx config
RUN rm /etc/nginx/conf.d/default.conf

# Copy built static assets
COPY --from=builder /src/frontend/dist /usr/share/nginx/html

# Copy custom nginx config
COPY nginx.conf /etc/nginx/conf.d/mermaiddash.conf

EXPOSE 80

CMD ["nginx", "-g", "daemon off;"]
