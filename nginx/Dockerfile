ARG BASE_IMAGE="ghcr.io/wardenenv/nginx"
ARG NGINX_VERSION="1.31"

FROM ${BASE_IMAGE}:${NGINX_VERSION}

LABEL org.opencontainers.image.authors="ivan@ecom.dev" \
      org.opencontainers.image.source="https://github.com/EcomDev/warden-extra-images" \
      org.opencontainers.image.description="Warden Nginx image with Tideways and configurable APM upstream routing"

ENV NGINX_UPSTREAM_TIDEWAYS_HOST="php-tideways" \
    NGINX_UPSTREAM_TIDEWAYS_PORT="9000" \
    NGINX_APM=""

COPY default.conf.template /etc/nginx/conf.d/default.conf.template
COPY --chmod=0755 nginx-entrypoint.sh /usr/local/bin/nginx-entrypoint.sh

CMD ["/usr/local/bin/nginx-entrypoint.sh"]
