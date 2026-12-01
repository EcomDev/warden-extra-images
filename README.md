# 🐳 Warden Extra Images

[![PHP-FPM Tideways Images](https://github.com/EcomDev/warden-extra-images/actions/workflows/php-fpm-tideways.yml/badge.svg)](https://github.com/EcomDev/warden-extra-images/actions/workflows/php-fpm-tideways.yml)
[![Nginx Images](https://github.com/EcomDev/warden-extra-images/actions/workflows/nginx.yml/badge.svg)](https://github.com/EcomDev/warden-extra-images/actions/workflows/nginx.yml)

Pre-built multi-architecture (`linux/amd64`, `linux/arm64`) Docker images extending official [`wardenenv/images`](https://github.com/wardenenv/images) with Tideways APM profiling and configurable Nginx APM upstream routing.

## ✨ Features

- 📦 **Ready-to-use Tideways PHP-FPM images**: Built daily on top of `ghcr.io/wardenenv/php-fpm:<version>-magento2` (PHP 8.3+) with the latest Tideways PHP extension and CLI from `https://app.tideways.io/api/current-versions`.
- 🔀 **APM-aware Warden Nginx images**: Built daily for every `ghcr.io/wardenenv/nginx:<version>` tag with automatic routing to `php-tideways` (via `TIDEWAYS_SESSION` cookie, `X-Tideways-Profiler` header, or `NGINX_APM=tideways`), while preserving Blackfire, SPX, and Xdebug routing and bypassing `/static/` and `/media/`.

## 📦 Available Images

All images are published daily to GitHub Container Registry under:

```
ghcr.io/ecomdev/warden-extra-images/<image>:<tag>
```

### PHP-FPM with Tideways (`php-fpm`)

Built for every Magento 2 PHP 8.3+ image published in `wardenenv/images`:

- `ghcr.io/ecomdev/warden-extra-images/php-fpm:<php_version>-magento2-tideways` (e.g. `8.3-magento2-tideways`, `8.4-magento2-tideways`, `8.5-magento2-tideways`)

Default environment variables (overridable in `.warden/warden-env.yml` or `.env`):

| Variable | Default | Description |
| --- | --- | --- |
| `TIDEWAYS_APIKEY` | `""` | Project API key for PHP tracing/profiling |
| `TIDEWAYS_CLI_TOKEN` | `""` | Tideways CLI token auto-imported into `~/.tideways/settings.json` on container startup (also accepts `TIDEWAYS_INIT_API_TOKEN`) |
| `TIDEWAYS_CLI_ENDPOINT` | `""` | Optional custom Tideways endpoint for CLI import |
| `TIDEWAYS_SERVICE` | `app` | Service name reported to Tideways |
| `TIDEWAYS_SAMPLERATE` | `25` | Trace sample rate percentage |
| `TIDEWAYS_CONNECTION` | `tcp://tideways-daemon:9135` | Tideways daemon socket/TCP connection |

### Nginx with APM Routing (`nginx`)

Built for every Nginx version published in `wardenenv/images`:

- `ghcr.io/ecomdev/warden-extra-images/nginx:<nginx_version>` (e.g. `1.16` through `1.31`)

Additional environment variables (overridable in `.warden/warden-env.yml` or `.env`):

| Variable | Default | Description |
| --- | --- | --- |
| `NGINX_UPSTREAM_TIDEWAYS_HOST` | `php-tideways` | Tideways PHP-FPM upstream host |
| `NGINX_UPSTREAM_TIDEWAYS_PORT` | `9000` | Tideways PHP-FPM upstream port |
| `NGINX_APM` | `""` | Force default APM upstream (`tideways`, `blackfire`, or `spx`) for non-static requests |

## 🚀 Usage in Warden

Add the following to your project's `.warden/warden-env.yml`:

```yaml
x-volumes: &volumes
  - ${WARDEN_SSL_DIR}/rootca/certs:/etc/ssl/warden-rootca-cert:ro
  - ${WARDEN_COMPOSER_DIR}:/home/www-data/.composer:cached
  - .${WARDEN_WEB_ROOT:-}/:/var/www/html:cached

x-extra_hosts: &extra_hosts
  - ${TRAEFIK_DOMAIN}:${TRAEFIK_ADDRESS:-0.0.0.0}
  - ${TRAEFIK_SUBDOMAIN:-app}.${TRAEFIK_DOMAIN}:${TRAEFIK_ADDRESS:-0.0.0.0}

services:
  nginx:
    image: ghcr.io/ecomdev/warden-extra-images/nginx:${NGINX_VERSION:-1.31}
    environment:
      - NGINX_APM

  php-tideways:
    image: ghcr.io/ecomdev/warden-extra-images/php-fpm:${PHP_VERSION:-8.4}-magento2-tideways
    environment:
      - TRAEFIK_DOMAIN
      - TRAEFIK_SUBDOMAIN
      - TIDEWAYS_APIKEY
      - TIDEWAYS_SERVICE=${TIDEWAYS_SERVICE:-app}
      - TIDEWAYS_SAMPLERATE=${TIDEWAYS_SAMPLERATE:-25}
      - SSH_AUTH_SOCK=${SSH_AUTH_SOCK_PATH_ENV:-/tmp/ssh-auth.sock}
      - NODE_VERSION=${NODE_VERSION:-20}
      - COMPOSER_VERSION=${COMPOSER_VERSION:-2}
      - COMPOSER_MEMORY_LIMIT=-1
    volumes: *volumes
    extra_hosts: *extra_hosts
    depends_on:
      - php-fpm
      - tideways-daemon

  tideways-daemon:
    image: ghcr.io/tideways/daemon
    command:
      - --env=staging
      - --hostname=tideways-daemon
```

Then configure your `.env` as needed:

```dotenv
TIDEWAYS_APIKEY=your-api-key
NGINX_APM=tideways # optional: route all non-static traffic through php-tideways
```

### Optional Warden `tideways` CLI command

Create `.warden/commands/tideways.cmd` to invoke the Tideways CLI inside `php-tideways` via `warden tideways ...`:

```bash
#!/usr/bin/env bash
[[ ! ${WARDEN_DIR} ]] && >&2 echo -e "\033[31mThis script is not intended to be run directly!\033[0m" && exit 1

WARDEN_ENV_PATH="$(locateEnvPath)" || exit $?
loadEnvConfig "${WARDEN_ENV_PATH}" || exit $?

WARDEN_ENV_TIDEWAYS_COMMAND=${WARDEN_ENV_TIDEWAYS_COMMAND:-tideways}
WARDEN_ENV_TIDEWAYS_CONTAINER=${WARDEN_ENV_TIDEWAYS_CONTAINER:-php-tideways}

trap '' ERR

"$WARDEN_BIN" env exec "${WARDEN_ENV_TIDEWAYS_CONTAINER}" \
    "${WARDEN_ENV_TIDEWAYS_COMMAND}" "${WARDEN_PARAMS[@]}" "$@"
```

## 🧪 Local Development & Testing

Discover current upstream versions:

```bash
./scripts/discover-php-versions.sh
./scripts/discover-nginx-versions.sh
```

Build and smoke-test images locally:

```bash
docker build -t local/php-fpm:8.4-magento2-tideways \
    --build-arg PHP_VERSION=8.4 \
    php-fpm/tideways
./tests/smoke-test.sh php-fpm local/php-fpm:8.4-magento2-tideways 8.4

docker build -t local/nginx:1.31 \
    --build-arg NGINX_VERSION=1.31 \
    nginx
./tests/smoke-test.sh nginx local/nginx:1.31
```

## License

Licensed under the [Apache License, Version 2.0](./LICENSE). Copyright © EcomDev B.V.
