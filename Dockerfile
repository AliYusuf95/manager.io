FROM alpine:latest AS build

ARG MANAGER_VERSION
ARG TARGETARCH

RUN apk --no-cache add curl

# Download and extract the ManagerServer binary (TARGETARCH is amd64 or arm64)
RUN case "$TARGETARCH" in arm64) TARGET=arm64;; *) TARGET=x64;; esac; \
    mkdir /out; \
    curl -fsSL "https://github.com/managerhq/Manager/releases/download/${MANAGER_VERSION}/ManagerServer-linux-${TARGET}.tar.gz" \
    | tar -xz -C /out

# .NET 10 images are Ubuntu-only and Ubuntu's chromium is a snap stub, so use Debian and add the
# libraries the self-contained binary needs (same set as dotnet/runtime-deps).
FROM debian:trixie-slim

ARG MANAGER_VERSION
LABEL build_version="version:- ${MANAGER_VERSION}"

# Manager finds /usr/bin/chromium by itself and launches it with --no-sandbox, so no wrapper or env var is needed.
# Chromium renders the PDFs using system fonts only: Liberation matches Arial's metrics, Noto covers Arabic.
RUN apt-get update \
 && DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends \
      ca-certificates tzdata libicu76 libssl3t64 \
      curl chromium fonts-liberation fonts-noto-core \
 && apt-get clean \
 && rm -rf /var/lib/apt/lists/*

# Same tweaks as the official image: allow older SMTP servers, use less memory
RUN sed -i "s|DEFAULT@SECLEVEL=2|DEFAULT@SECLEVEL=1|g" /etc/ssl/openssl.cnf
ENV ASPNETCORE_URLS=http://*:8080 \
    DOTNET_GCServer=0 \
    DOTNET_HOSTBUILDER__RELOADCONFIGONCHANGE=false

WORKDIR /opt/manager-server
COPY --from=build --chmod=755 /out/ .

HEALTHCHECK --interval=10s --timeout=5s --retries=3 \
    CMD u="${ASPNETCORE_URLS%%;*}"; p="${u##*:}"; curl --fail -s -o /dev/null "http://localhost:${p%%/*}/healthz" || exit 1

CMD ["/opt/manager-server/ManagerServer","--path","/data"]

VOLUME /data
EXPOSE 8080
