# Desktop-only derivative of the exact reviewed upstream image.
ARG COOLIFY_BASE
ARG NODE_IMAGE
FROM ${NODE_IMAGE} AS node
FROM ${COOLIFY_BASE}
ARG TARGETARCH
USER root
# Preserve the upstream Alpine branch; Node is a copied upstream binary,
# not an apk-installed package. Replace it with the reviewed fixed LTS patch.
RUN apk upgrade --no-cache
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
