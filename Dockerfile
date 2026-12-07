# No BuildKit-only features (RUN --mount): Cloud Run builds repositories with
# the classic docker build.

# ── 0. Development: the Vite dev server, for compose.dev.yaml ───────────────
# Nothing is built into the image: the source is mounted, so edits show up in
# the browser at once. See compose.dev.yaml.
FROM node:26-alpine AS dev
WORKDIR /app
# Node no longer ships corepack. pnpm then switches itself to the version in
# package.json's packageManager.
RUN npm install --global pnpm
EXPOSE 8080
CMD ["sh", "-c", "pnpm install --frozen-lockfile=false && pnpm dev"]

# ── 1. Build the app (Vue + Keston UI) ──────────────────────────────────────
FROM node:26-alpine AS build
WORKDIR /app
COPY package.json pnpm-lock.yaml pnpm-workspace.yaml ./
# Node no longer ships corepack: install the pnpm package.json asks for.
RUN npm install --global "$(node -p 'require("./package.json").packageManager')"
RUN pnpm install --frozen-lockfile
COPY . .
# The footer shows the build: pass the commit with --build-arg APP_BUILD=<sha>.
ARG APP_BUILD=""
ENV APP_BUILD=$APP_BUILD
RUN pnpm build

# ── 2. The server (Go): serves the app, and its own API at /api ─────────────
FROM golang:1.27-alpine AS server
WORKDIR /src
COPY api/go.mod ./
COPY api/cmd ./cmd
COPY api/internal ./internal
RUN CGO_ENABLED=0 go build -trimpath -ldflags="-s -w" -o /keston-admin ./cmd/keston-admin

# ── 3. Run it: no shell, no package manager, a non-root user ────────────────
# KESTON_ID_URL (Keston ID's public address, for signing in) and
# KESTON_API_SERVICES (where its services are) are set on the container.
FROM gcr.io/distroless/static-debian12:nonroot
COPY --from=server /keston-admin /keston-admin
COPY --from=build /app/dist /srv
EXPOSE 8080
HEALTHCHECK --interval=10s --timeout=3s --start-period=5s --retries=3 CMD ["/keston-admin", "healthcheck"]
ENTRYPOINT ["/keston-admin"]
CMD ["serve"]
