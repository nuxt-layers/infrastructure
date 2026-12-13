ARG JAVA_IMAGE=scratch
FROM ${JAVA_IMAGE} AS unpack
ARG JENA_SHA512
COPY jena.tar.gz /tmp/jena.tar.gz
RUN printf '%s  /tmp/jena.tar.gz\n' "$JENA_SHA512" | sha512sum -c - \
    && mkdir /jena && tar -xzf /tmp/jena.tar.gz -C /jena --strip-components=1
FROM ${JAVA_IMAGE}
RUN apt-get update && apt-get install -y --no-install-recommends --only-upgrade libc6 libc-bin \
    && dpkg --compare-versions "$(dpkg-query -W -f='${source:Version}' libc6)" ge '2.39-0ubuntu8.13' \
    && rm -rf /var/lib/apt/lists/*
COPY --from=unpack /jena/lib/ /jena/lib/
COPY --from=unpack /jena/LICENSE /jena/NOTICE /jena/
COPY Reason.java /runtime/Reason.java
USER 65534:65534
ENTRYPOINT ["timeout","90s","java","-Xmx256m","-Djava.io.tmpdir=/tmp","-cp","/jena/lib/*","/runtime/Reason.java"]
