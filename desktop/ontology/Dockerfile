ARG JAVA_IMAGE
FROM ${JAVA_IMAGE} AS unpack
ARG JENA_SHA512
COPY jena.tar.gz /tmp/jena.tar.gz
RUN printf '%s  /tmp/jena.tar.gz\n' "$JENA_SHA512" | sha512sum -c - \
    && mkdir /jena && tar -xzf /tmp/jena.tar.gz -C /jena --strip-components=1
FROM ${JAVA_IMAGE}
COPY --from=unpack /jena/lib/ /jena/lib/
COPY --from=unpack /jena/LICENSE /jena/NOTICE /jena/
COPY Reason.java /runtime/Reason.java
USER 65534:65534
ENTRYPOINT ["timeout","90s","java","-Xmx256m","-Djava.io.tmpdir=/tmp","-cp","/jena/lib/*","/runtime/Reason.java"]
