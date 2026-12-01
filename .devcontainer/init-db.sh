#!/bin/sh
set -e

# docker run fails when the name already exists, so create only when missing;
# an existing (possibly stopped) container just needs starting.
if docker inspect teslamate-db >/dev/null 2>&1; then
  docker start teslamate-db >/dev/null
else
  docker run -d --name teslamate-db \
    -e POSTGRES_PASSWORD=postgres \
    -e POSTGRES_DB=teslamate_dev \
    -p 127.0.0.1:5432:5432 \
    postgres:18
fi

# Postgres must answer before mix touches it. Without pg_isready the loop below
# would retry forever, so fail fast instead.
if ! command -v pg_isready >/dev/null 2>&1; then
  echo "pg_isready not found; postgresql-client is missing from the devcontainer image" >&2
  exit 1
fi

attempt=0
until pg_isready -h localhost -p 5432 -U postgres -d teslamate_dev >/dev/null 2>&1; do
  attempt=$((attempt + 1))
  if [ "$attempt" -ge 60 ]; then
    echo "Postgres was not ready after 60s; inspect with: docker logs teslamate-db" >&2
    exit 1
  fi
  sleep 1
done

mix deps.get
mix setup

MIX_ENV=test mix ecto.setup
