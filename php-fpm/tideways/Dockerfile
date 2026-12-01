ARG BASE_IMAGE="ghcr.io/wardenenv/php-fpm"
ARG PHP_VERSION="8.4"
ARG IMAGE_VARIANT="magento2"

FROM ${BASE_IMAGE}:${PHP_VERSION}-${IMAGE_VARIANT}

ARG TARGETARCH
# Current versions: https://app.tideways.io/api/current-versions
ARG TIDEWAYS_VERSION="5.48.0"
ARG TIDEWAYS_CLI_VERSION="1.4.0"

LABEL org.opencontainers.image.authors="ivan@ecom.dev" \
      org.opencontainers.image.source="https://github.com/EcomDev/warden-extra-images" \
      org.opencontainers.image.description="Warden PHP-FPM image with Tideways PHP extension and CLI"

ENV TIDEWAYS_SERVICE="app" \
    TIDEWAYS_SAMPLERATE="25" \
    TIDEWAYS_CONNECTION="tcp://tideways-daemon:9135"

USER root

RUN set -eux; \
    arch="${TARGETARCH:-$(uname -m)}"; \
    case "${arch}" in \
        amd64|x86_64) ext_arch="x86_64"; cli_arch="amd64" ;; \
        arm64|aarch64) ext_arch="arm64"; cli_arch="arm64" ;; \
        *) echo "Unsupported architecture: ${arch}" >&2; exit 1 ;; \
    esac; \
    workdir="$(mktemp -d)"; \
    trap 'rm -rf "${workdir}"' EXIT; \
    curl -fsSL "https://tideways.s3.amazonaws.com/extension/${TIDEWAYS_VERSION}/tideways-php-${TIDEWAYS_VERSION}-${ext_arch}.tar.gz" \
        | tar -xz -C "${workdir}"; \
    bash "${workdir}/tideways-php-${TIDEWAYS_VERSION}/install.sh"; \
    curl -fsSL "https://tideways.s3.amazonaws.com/cli/${TIDEWAYS_CLI_VERSION}/tideways-cli_linux_${cli_arch}-${TIDEWAYS_CLI_VERSION}.tar.gz" \
        | tar -xz -C "${workdir}"; \
    install -m 0755 "${workdir}/tideways-cli_${TIDEWAYS_CLI_VERSION}/tideways" /usr/local/bin/tideways

COPY tideways.ini /etc/php.d/99-tideways.ini

RUN php -m | grep -qx "tideways" && test -x /usr/local/bin/tideways

USER www-data
