# Desktop-only derivative of the exact reviewed upstream image.
ARG COOLIFY_BASE=scratch
ARG NODE_IMAGE=scratch
# Rebuild Git LFS 3.8.1 with fixed network and compression modules; retain the Alpine package and its inventory.
ARG GO_IMAGE=golang:1.27.4-bookworm@sha256:ce59b41415e2524ae99926fe1f37ce48ba8c194dcbd2a56a65436cdcefa2bd34
FROM ${GO_IMAGE} AS lfs
ENV GOTOOLCHAIN=local CGO_ENABLED=0 GOFLAGS=-mod=mod
WORKDIR /src
RUN git init upstream \
    && git -C upstream fetch --depth 1 https://github.com/git-lfs/git-lfs.git refs/tags/v3.8.1 \
    && git -C upstream checkout --detach FETCH_HEAD \
    && test "$(git -C upstream rev-parse HEAD)" = a662a6dbfedf706cfa9fc7a5b7bcc7ba2e2c8a65 \
    && cp upstream/git-lfs.go main.go \
    && go mod init github.com/nuxt-layers/infrastructure/git-lfs-runtime \
    && go get github.com/git-lfs/git-lfs/v3@v3.8.1 golang.org/x/net@v0.62.0 github.com/klauspost/compress@v1.20.2 \
    && go mod tidy && go mod download && go mod verify \
    && mkdir -p /out \
    && go build -mod=readonly -trimpath -buildvcs=true -ldflags='-s -w -X github.com/git-lfs/git-lfs/v3/config.GitCommit=v3.8.1-security' -o /out/git-lfs . \
    && go version -m /out/git-lfs > /out/modules.txt \
    && grep -E 'dep[[:space:]]+golang.org/x/net[[:space:]]+v0[.]62[.]0[[:space:]]' /out/modules.txt \
    && grep -E 'dep[[:space:]]+github.com/klauspost/compress[[:space:]]+v1[.]20[.]2[[:space:]]' /out/modules.txt \
    && cp go.mod go.sum upstream/LICENSE.md /out/
FROM ${NODE_IMAGE} AS node
FROM ${COOLIFY_BASE}
ARG TARGETARCH
USER root
# Upgrade Alpine distribution packages without discarding Coolify's
# separately signed, tagged upstream NGINX repository or resetting world pins.
# The NGINX vendor repository is not an Alpine distribution repository.
RUN set -eu; \
    case "$(cat /etc/alpine-release)" in 3.24.*|3.25.*) ;; *) echo 'Unsupported Alpine release' >&2; exit 1 ;; esac; \
    nginx_repo='@nginx https://nginx.org/packages/mainline/alpine/v3.24/main'; \
    grep -qxF "$nginx_repo" /etc/apk/repositories; \
    test -s /etc/apk/keys/nginx_signing.rsa.pub; \
    grep -Eq '^nginx@nginx([=<>~].*)?$' /etc/apk/world; \
    mkdir -p /usr/share/nuxt-layers/build-evidence; \
    cp /etc/apk/world /usr/share/nuxt-layers/build-evidence/apk-world.before; \
    printf '%s\n' 'https://dl-cdn.alpinelinux.org/alpine/v3.25/main' 'https://dl-cdn.alpinelinux.org/alpine/v3.25/community' "$nginx_repo" > /etc/apk/repositories; \
    apk upgrade --no-cache; \
    case "$(cat /etc/alpine-release)" in 3.25.*) ;; *) echo 'Alpine release migration incomplete' >&2; exit 1 ;; esac; \
    apk add --no-cache 'nginx@nginx>=1.31.10-r1'; \
    for requirement in 'musl>=1.2.6-r6' 'musl-utils>=1.2.6-r6' 'busybox>=1.38.0-r9' 'busybox-binsh>=1.38.0-r9' 'ssl_client>=1.38.0-r9' 'openssh-client-common>=10.6_p2-r0' 'openssh-client-default>=10.6_p2-r0' 'openssh-keygen>=10.6_p2-r0' 'git>=2.56.1-r0' 'git-init-template>=2.56.1-r0' 'git-lfs>=3.8.1-r0'; do \
        package="${requirement%%>*}"; \
        if apk info -e "$package" >/dev/null 2>&1; then apk add --no-cache "$requirement"; fi; \
    done; \
    mkdir -p /usr/share/nuxt-layers/build-evidence; \
    apk info -vv > /usr/share/nuxt-layers/build-evidence/alpine-runtime-packages.txt; \
    cp /etc/apk/repositories /usr/share/nuxt-layers/build-evidence/apk-repositories.txt; \
    cp /etc/apk/world /usr/share/nuxt-layers/build-evidence/apk-world.after; \
    apk policy nginx; \
    nginx -v; \
    php -v
COPY --from=node /usr/local/bin/node /usr/local/bin/node
COPY --from=lfs /out/git-lfs /usr/bin/git-lfs
COPY --from=lfs /out/modules.txt /out/go.mod /out/go.sum /out/LICENSE.md /usr/share/nuxt-layers/build-evidence/git-lfs/
# Upstream 4.7.10 bundles cloudflared 2026.11.2; replace the binary with
# the verified newer release carrying x/net v0.62.0.
RUN set -eu; \
    case "$TARGETARCH" in \
      amd64) digest=55a73f40dfac9bee4a3bde83d8e8ff9364ba35816c4921adca949dc4fb9ba3ef ;; \
      arm64) digest=113022beb797eb4bb1fa4a32f451aac7ea013dbfad1a55ee22b59c424bf2d373 ;; \
      *) echo 'Unsupported cloudflared architecture' >&2; exit 1 ;; \
    esac; \
    curl --fail --silent --show-error --location "https://github.com/cloudflare/cloudflared/releases/download/2026.12.0/cloudflared-linux-$TARGETARCH" -o /tmp/cloudflared; \
    printf '%s  /tmp/cloudflared\n' "$digest" | sha256sum -c -; \
    install -m 0755 /tmp/cloudflared /usr/local/bin/cloudflared; \
    rm /tmp/cloudflared
USER www-data
COPY --chown=www-data:www-data enable-desktop-volume-paths.php /tmp/enable-desktop-volume-paths.php
RUN php /tmp/enable-desktop-volume-paths.php \
    && php -l /var/www/html/app/Models/Server.php \
    && rm /tmp/enable-desktop-volume-paths.php
