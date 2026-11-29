ARG POSTGRES_BASE
FROM ${POSTGRES_BASE}
ARG PGBACKREST_VERSION
RUN test -n "$PGBACKREST_VERSION" && apt-get update \
    && apt-get install -y --no-install-recommends "pgbackrest=$PGBACKREST_VERSION" \
    && rm -rf /var/lib/apt/lists/*
COPY pgbackrest.conf /etc/pgbackrest/pgbackrest.conf
COPY backrest entrypoint /usr/local/bin/
RUN chmod 755 /usr/local/bin/backrest /usr/local/bin/entrypoint \
    && ln -s /usr/local/bin/backrest /usr/local/bin/pgbackrest-local
ENTRYPOINT ["/usr/local/bin/entrypoint"]
CMD ["postgres"]
