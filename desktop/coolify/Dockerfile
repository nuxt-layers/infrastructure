# Desktop-only derivative of the exact reviewed upstream image.
ARG COOLIFY_BASE
FROM ${COOLIFY_BASE}
COPY --chown=www-data:www-data enable-desktop-volume-paths.php /tmp/enable-desktop-volume-paths.php
RUN php /tmp/enable-desktop-volume-paths.php \
    && php -l /var/www/html/app/Models/Server.php \
    && rm /tmp/enable-desktop-volume-paths.php
