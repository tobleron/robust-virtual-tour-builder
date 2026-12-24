# syntax=docker/dockerfile:1

FROM node:20-bookworm-slim AS frontend-builder
WORKDIR /app
COPY package*.json ./
COPY rescript.json ./
COPY rsbuild.config.mjs ./
COPY postcss.config.js ./
COPY tailwind.config.js ./
COPY scripts ./scripts
COPY src ./src
COPY tests ./tests
COPY css ./css
COPY public ./public
COPY jsconfig.json ./
COPY index.html ./
RUN npm install -g npm@11.6.2
RUN npm ci
RUN npm run build

# Pinned to the toolchain CI builds with, and to the MSRV the backend declares:
# sqlx 0.9 needs rustc 1.94.
FROM rust:1.94-bookworm AS backend-builder
WORKDIR /app/backend
ENV CARGO_PROFILE_RELEASE_LTO=false
ENV CARGO_PROFILE_RELEASE_CODEGEN_UNITS=16
COPY backend/Cargo.toml backend/Cargo.lock backend/build.rs ./
COPY backend/src ./src
COPY backend/migrations ./migrations
# The manifest declares a test target (bench_transcode). Cargo parses the whole
# manifest before building, so the file has to be present even though a release
# build never compiles it.
COPY backend/tests ./tests
RUN cargo build --release

FROM debian:bookworm-slim
WORKDIR /app/backend

# curl is here for the healthcheck below; ffmpeg is required at runtime by the
# video export path.
RUN apt-get update \
  && apt-get install -y --no-install-recommends ca-certificates curl ffmpeg \
  && rm -rf /var/lib/apt/lists/* \
  && groupadd --system --gid 10001 app \
  && useradd --system --uid 10001 --gid app --home-dir /app --shell /usr/sbin/nologin app

COPY --from=backend-builder /app/backend/target/release/backend /app/backend/backend
COPY --from=backend-builder /app/backend/migrations /app/backend/migrations
COPY --from=frontend-builder /app/dist /app/dist
COPY --from=frontend-builder /app/public /app/public

# The server writes its SQLite database and uploads under data/, the geocoding
# cache under ../cache and logs under ../logs, all relative to /app/backend.
RUN mkdir -p /app/backend/data /app/cache /app/logs \
  && chown -R app:app /app/backend/data /app/cache /app/logs

ENV NODE_ENV=production
ENV RUST_LOG=info
ENV PORT=8080
EXPOSE 8080

USER app

# /health is the cheap liveness route: it does not touch the database or disk,
# so a degraded disk does not make the container look dead. Use /api/health for
# the deeper readiness check.
HEALTHCHECK --interval=30s --timeout=5s --start-period=20s --retries=3 \
  CMD curl -fsS "http://127.0.0.1:${PORT}/health" || exit 1

CMD ["/app/backend/backend"]
