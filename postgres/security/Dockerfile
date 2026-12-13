# Fresh Desktop PostgreSQL 18 base. Preserve upstream entrypoint, data layout and server package.
ARG POSTGRES_BASE=scratch
ARG GO_IMAGE=scratch
FROM ${GO_IMAGE} AS gosu
ENV GOTOOLCHAIN=local CGO_ENABLED=0
WORKDIR /src
RUN git init . \
    && git fetch --depth 1 https://github.com/tianon/gosu.git 29b939aa5bd4dc588af765b8248f6e39150d2565 \
    && git checkout --detach FETCH_HEAD \
    && test "$(git rev-parse HEAD)" = 29b939aa5bd4dc588af765b8248f6e39150d2565 \
    && go mod download && go mod verify \
    && mkdir -p /out \
    && go build -mod=readonly -trimpath -buildvcs=true -o /out/gosu . \
    && go version -m /out/gosu > /out/gosu-build.txt \
    && cp LICENSE /out/gosu.LICENSE
FROM ${POSTGRES_BASE}
RUN set -eu; \
    server_version="$(dpkg-query -W -f='${Version}' postgresql-18)"; \
    apt-get update; \
    packages="$(dpkg-query -W -f='${binary:Package}\t${source:Package}\n' | awk '$2 ~ /^(util-linux|glibc|zlib|pam)$/ {print $1}')"; \
    test -n "$packages"; \
    apt-get install -y --no-install-recommends --only-upgrade $packages; \
    test "$(dpkg-query -W -f='${Version}' postgresql-18)" = "$server_version"; \
    dpkg --compare-versions "$(dpkg-query -W -f='${source:Version}' util-linux)" ge '2.38.1-5+deb12u4'; \
    dpkg --compare-versions "$(dpkg-query -W -f='${source:Version}' libc6)" ge '2.36-9+deb12u15'; \
    dpkg --compare-versions "$(dpkg-query -W -f='${source:Version}' zlib1g)" ge '1:1.2.13.dfsg-1+deb12u1'; \
    dpkg --compare-versions "$(dpkg-query -W -f='${source:Version}' libpam0g)" ge '1.5.2-6+deb12u3'; \
    rm -rf /var/lib/apt/lists/*; \
    mkdir -p /usr/share/nuxt-layers/build-evidence; \
    dpkg-query -W > /usr/share/nuxt-layers/build-evidence/postgres-base-packages.tsv
COPY --from=gosu /out/gosu /usr/local/bin/gosu
COPY --from=gosu /out/gosu-build.txt /out/gosu.LICENSE /usr/share/nuxt-layers/build-evidence/
