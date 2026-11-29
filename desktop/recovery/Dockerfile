ARG DATABASE_BASE
FROM ${DATABASE_BASE}
ARG PGBACKREST_VERSION
RUN test -n "$PGBACKREST_VERSION" && apt-get update && apt-get install -y --no-install-recommends "pgbackrest=$PGBACKREST_VERSION" && rm -rf /var/lib/apt/lists/*
COPY pgbackrest.conf /etc/pgbackrest/pgbackrest.conf
