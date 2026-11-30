ARG BASE_IMAGE
FROM ${BASE_IMAGE}
ARG CHRONY_VERSION
RUN test -n "$CHRONY_VERSION" && apt-get update && apt-get install -y --no-install-recommends "chrony=$CHRONY_VERSION" ca-certificates && rm -rf /var/lib/apt/lists/*
COPY chrony.conf /etc/chrony/nuxt-utc.conf
ENV LC_ALL=C
ENTRYPOINT ["chronyd","-d","-x","-u","root","-f","/etc/chrony/nuxt-utc.conf"]
