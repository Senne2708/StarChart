# syntax=docker/dockerfile:1

# Builds and runs the server only (not the desktop app). `fly deploy` uses this,
# see docs/deployment-fly.md.

FROM rust:1-bookworm AS build
WORKDIR /src
COPY . .
# The cache mounts keep downloaded crates and compiled dependencies between builds,
# so a redeploy only recompiles what changed. They aren't part of the image, so the
# binary is copied out in the same step.
RUN --mount=type=cache,target=/usr/local/cargo/registry \
    --mount=type=cache,target=/src/target \
    cargo build --release --locked -p star_chart_server \
    && cp target/release/star_chart_server /star_chart_server

FROM debian:bookworm-slim
# sqlite3 isn't used by the server (SQLite is built into it). It's there for taking
# backups over `fly ssh console`.
RUN apt-get update \
    && apt-get install -y --no-install-recommends sqlite3 \
    && rm -rf /var/lib/apt/lists/*
COPY --from=build /star_chart_server /usr/local/bin/star_chart_server
# app.db (and logs/, if not logging to stdout) are created in the working
# directory, which is where fly.toml mounts the volume
WORKDIR /data
CMD ["star_chart_server"]
