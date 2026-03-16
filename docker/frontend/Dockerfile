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

RUN npm ci \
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
