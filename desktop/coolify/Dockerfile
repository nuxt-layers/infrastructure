# Desktop-only derivative of the exact reviewed upstream image.
ARG COOLIFY_BASE=scratch
ARG NODE_IMAGE=scratch
FROM ${NODE_IMAGE} AS node
FROM ${COOLIFY_BASE}
ARG TARGETARCH
USER root
# Upgrade the complete Alpine runtime to the supported stable branch; preserve Coolify and its Node runtime.
RUN set -eu; \
    case "$(cat /etc/alpine-release)" in 3.24.*|3.25.*) ;; *) echo 'Unsupported Alpine release' >&2; exit 1 ;; esac; \
    printf '%s\n' 'https://dl-cdn.alpinelinux.org/alpine/v3.25/main' 'https://dl-cdn.alpinelinux.org/alpine/v3.25/community' > /etc/apk/repositories; \
    apk upgrade --no-cache --available; \
    for requirement in 'musl>=1.2.6-r6' 'musl-utils>=1.2.6-r6' 'busybox>=1.38.0-r9' 'busybox-binsh>=1.38.0-r9' 'ssl_client>=1.38.0-r9' 'openssh-client-common>=10.6_p2-r0' 'openssh-client-default>=10.6_p2-r0' 'openssh-keygen>=10.6_p2-r0' 'git>=2.56.1-r0' 'git-init-template>=2.56.1-r0' 'git-lfs>=3.8.1-r0'; do \
        package="${requirement%%>*}"; \
        if apk info -e "$package" >/dev/null 2>&1; then apk add --no-cache "$requirement"; fi; \
    done; \
    mkdir -p /usr/share/nuxt-layers/build-evidence; \
    apk info -vv > /usr/share/nuxt-layers/build-evidence/alpine-runtime-packages.txt
COPY --from=node /usr/local/bin/node /usr/local/bin/node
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
