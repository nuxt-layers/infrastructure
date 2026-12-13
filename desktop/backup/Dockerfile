ARG POSTGRES_BASE
FROM ${POSTGRES_BASE}
ARG PGBACKREST_VERSION
RUN server_version="$(dpkg-query -W -f='${Version}' postgresql-18)" \
    && test -n "$PGBACKREST_VERSION" && apt-get update \
    && apt-get install -y --no-install-recommends "pgbackrest=$PGBACKREST_VERSION" \
    && test "$(dpkg-query -W -f='${Version}' postgresql-18)" = "$server_version" \
    && rm -rf /var/lib/apt/lists/* \
    && mkdir -p /usr/share/nuxt-layers/build-evidence \
    && dpkg-query -W > /usr/share/nuxt-layers/build-evidence/backup-runtime-packages.tsv
COPY pgbackrest.conf /etc/pgbackrest/pgbackrest.conf
COPY backrest entrypoint schedule /usr/local/bin/
RUN chmod 755 /usr/local/bin/backrest /usr/local/bin/entrypoint /usr/local/bin/schedule \
    && ln -s /usr/local/bin/backrest /usr/local/bin/pgbackrest-local
ENTRYPOINT ["/usr/local/bin/entrypoint"]
CMD ["postgres"]
