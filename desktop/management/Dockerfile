# Local Desktop management host; derived from the upstream v4.7.9 testing-host design.
# No upstream static SSH key or host filesystem mounts.
ARG CLI_IMAGE=scratch
# The legacy default is retained only for existing installation reconciliation.
ARG MANAGEMENT_BASE=debian:13-slim
FROM ${CLI_IMAGE} AS cli
FROM ${MANAGEMENT_BASE}
RUN apt-get update && apt-get upgrade -y --no-install-recommends && apt-get install -y --no-install-recommends openssh-server openssh-client curl wget git jq jc ca-certificates tzdata && rm -rf /var/lib/apt/lists/* \
    && mkdir -p /usr/share/nuxt-layers/build-evidence \
    && dpkg-query -W > /usr/share/nuxt-layers/build-evidence/management-runtime-packages.tsv
COPY --from=cli /usr/local/bin/docker /usr/local/bin/docker
COPY --from=cli /usr/local/libexec/docker/cli-plugins/ /usr/local/libexec/docker/cli-plugins/
RUN mkdir -p /run/sshd /root/.ssh && chmod 0700 /root/.ssh
COPY start.sh /usr/local/bin/start-management
COPY object-maintenance.sh monitor.sh /usr/local/bin/
RUN sed -i 's/\r$//' /usr/local/bin/start-management /usr/local/bin/object-maintenance.sh /usr/local/bin/monitor.sh && chmod 755 /usr/local/bin/object-maintenance.sh /usr/local/bin/monitor.sh
EXPOSE 22
ENTRYPOINT ["/bin/sh","/usr/local/bin/start-management"]
