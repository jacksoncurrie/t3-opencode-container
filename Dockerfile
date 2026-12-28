# syntax=docker/dockerfile:1
FROM node:24-trixie-slim

ENV DEBIAN_FRONTEND=noninteractive

RUN set -eux; \
    apt-get update; \
    apt-get install -y --no-install-recommends \
      build-essential \
      python3 \
      git \
      curl \
      ca-certificates \
      glab; \
    rm -rf /var/lib/apt/lists/*

# Node 24 ships with npm 11, which blocks install scripts by default;
# --allow-scripts enables the native builds t3 (node-pty) and opencode need.
# Stay on npm 11: npm 12 replaced --allow-scripts with a root package.json
# allowScripts policy that doesn't apply to global installs.
ARG T3_VERSION=0.1.18
ARG OPENCODE_VERSION=2.6.7
RUN set -eux; \
    npm install -g --allow-scripts=bun,@opencode/cli,node-pty,msgpackr-extract \
      "t3@${T3_VERSION}" \
      "@opencode/cli@${OPENCODE_VERSION}" \
      bun; \
    npm cache clean --force

ARG CA_CERT_FILE=
COPY ca/ /tmp/ca/
RUN set -eux; \
    if [ -n "${CA_CERT_FILE}" ]; then \
      test -s "/tmp/ca/${CA_CERT_FILE}"; \
      install -m 0644 "/tmp/ca/${CA_CERT_FILE}" /usr/local/share/ca-certificates/internal-ca.crt; \
      update-ca-certificates; \
    fi; \
    rm -rf /tmp/ca

# 1000 is taken by the base image's `node` user.
RUN useradd --create-home --shell /bin/bash --uid 1001 --user-group t3

COPY --chown=root:root entrypoint.sh /usr/local/bin/entrypoint.sh
RUN chmod +x /usr/local/bin/entrypoint.sh

USER t3
ENV HOME=/home/t3 \
    T3CODE_HOME=/home/t3/.t3 \
    T3CODE_HOST=0.0.0.0 \
    T3CODE_PORT=3773 \
    T3CODE_NO_BROWSER=true

EXPOSE 3773
ENTRYPOINT ["/usr/local/bin/entrypoint.sh"]
