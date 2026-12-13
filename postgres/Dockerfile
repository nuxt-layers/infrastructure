# Development image only until build, extension, upgrade and restore acceptance passes.
# The build stage and runtime use the same PostgreSQL major release and Debian variant.
ARG POSTGRES_BASE=postgres:18-bookworm@sha256:e742a2668255221388004f3a42b6150a2103f5054ab3a4a93ae9e4f01e551c35
FROM ${POSTGRES_BASE} AS extensions
ARG AGE_REF=PG18/v1.8.0-rc0
ARG AGE_SHA=e43dc1a12b78fba4acef9835b2b10379b8d243b4
ARG TEXTSEARCH_REF=v1.6.1
ARG PGMQ_REF=v1.13.2
ARG TEXTSEARCH_SHA=857aa8e74cee744a7893a19d67281517011c64f8
ARG PGMQ_SHA=51468f6ba2afeb4a4a9a67e9a532f37b590a0929
ARG VECTOR_SHA=f37c13f68b57d2c3472b2214fbcff699d6d34876
# Match PGXS headers to the actual pinned base server package; fail if apt no longer provides them.
RUN server_version="$(dpkg-query -W -f='${Version}' postgresql-18)" \
    && apt-get update && apt-get install -y --no-install-recommends \
    ca-certificates git make gcc g++ flex bison \
    "postgresql-server-dev-18=$server_version" libreadline-dev libicu-dev \
    && test "$(dpkg-query -W -f='${Version}' postgresql-18)" = "$server_version" \
    && rm -rf /var/lib/apt/lists/*
RUN mkdir -p /build-evidence && dpkg-query -W > /build-evidence/builder-packages.tsv
ENV PG_CONFIG=/usr/lib/postgresql/18/bin/pg_config
RUN git clone --depth 1 --branch "${AGE_REF}" https://github.com/apache/age.git /src/age \
    && test "$(git -C /src/age rev-parse HEAD)" = "${AGE_SHA}" \
    && make -C /src/age PG_CONFIG="${PG_CONFIG}" -j2 \
    && make -C /src/age PG_CONFIG="${PG_CONFIG}" install
RUN git clone --depth 1 --branch "${TEXTSEARCH_REF}" https://github.com/timescale/pg_textsearch.git /src/pg_textsearch \
    && test "$(git -C /src/pg_textsearch rev-parse HEAD)" = "${TEXTSEARCH_SHA}" \
    && make -C /src/pg_textsearch PG_CONFIG="${PG_CONFIG}" -j2 \
    && make -C /src/pg_textsearch PG_CONFIG="${PG_CONFIG}" install
RUN git clone --depth 1 --branch "${PGMQ_REF}" https://github.com/pgmq/pgmq.git /src/pgmq \
    && test "$(git -C /src/pgmq rev-parse HEAD)" = "${PGMQ_SHA}" \
    && make -C /src/pgmq/pgmq-extension PG_CONFIG="${PG_CONFIG}" \
    && make -C /src/pgmq/pgmq-extension PG_CONFIG="${PG_CONFIG}" install

# Vector support is provisioned in application databases; use remains owner-selected.
RUN git init /src/pgvector \
    && git -C /src/pgvector fetch --depth 1 https://github.com/pgvector/pgvector.git "${VECTOR_SHA}" \
    && git -C /src/pgvector checkout --detach FETCH_HEAD \
    && test "$(git -C /src/pgvector rev-parse HEAD)" = "${VECTOR_SHA}" \
    && make -C /src/pgvector PG_CONFIG="${PG_CONFIG}" OPTFLAGS="" -j2 \
    && make -C /src/pgvector PG_CONFIG="${PG_CONFIG}" install

RUN "$PG_CONFIG" --configure | grep -q -- '--with-icu' \
    && cp /src/age/LICENSE /build-evidence/age.LICENSE \
    && cp /src/age/NOTICE /build-evidence/age.NOTICE \
    && cp /src/pg_textsearch/LICENSE /build-evidence/pg_textsearch.LICENSE \
    && cp /src/pgvector/LICENSE /build-evidence/pgvector.LICENSE \
    && cp /src/pgmq/LICENSE /build-evidence/pgmq.LICENSE

FROM ${POSTGRES_BASE}
COPY --from=extensions /build-evidence/ /usr/share/nuxt-layers/build-evidence/
ARG CRON_PACKAGE_VERSION=1.6.8-2.pgdg12+1
# pg_cron requires the extension binary in the runtime, not only the builder.
RUN server_version="$(dpkg-query -W -f='${Version}' postgresql-18)" \
    && apt-get update && apt-get install -y --no-install-recommends "postgresql-18-cron${CRON_PACKAGE_VERSION:+=$CRON_PACKAGE_VERSION}" \
    && test "$(dpkg-query -W -f='${Version}' postgresql-18)" = "$server_version" \
    && rm -rf /var/lib/apt/lists/*
COPY --from=extensions /usr/lib/postgresql/18/lib/vector.so /usr/lib/postgresql/18/lib/
COPY --from=extensions /usr/lib/postgresql/18/lib/age.so /usr/lib/postgresql/18/lib/
COPY --from=extensions /usr/lib/postgresql/18/lib/pg_textsearch.so /usr/lib/postgresql/18/lib/
# SQL scripts and control files are installed by each upstream PGXS make install.
COPY --from=extensions /usr/share/postgresql/18/extension/ /usr/share/postgresql/18/extension/
RUN test -f /usr/share/postgresql/18/extension/pg_trgm.control \
    && test -f /usr/share/postgresql/18/extension/unaccent.control \
    && test -f /usr/share/postgresql/18/tsearch_data/unaccent.rules \
    && dpkg-query -W > /usr/share/nuxt-layers/build-evidence/runtime-packages.tsv
COPY init/ /docker-entrypoint-initdb.d/
