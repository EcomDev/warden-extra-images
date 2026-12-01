#!/usr/bin/env bash
set -euo pipefail

# Smoke tests built PHP-FPM Tideways and Nginx warden-extra-images containers.
#
# Usage:
#   ./tests/smoke-test.sh php-fpm <image> [expected_php_minor]
#   ./tests/smoke-test.sh nginx <image>

CONTAINERS=()

cleanup() {
  if [[ ${#CONTAINERS[@]} -gt 0 ]]; then
    docker rm -f "${CONTAINERS[@]}" >/dev/null 2>&1 || true
  fi
}
trap cleanup EXIT

log_section() {
  printf '\n=== %s ===\n' "$1"
}

pass() {
  printf '  [PASS] %s\n' "$1"
}

fail() {
  printf '::error::%s\n' "$1" >&2
  exit 1
}

assert_eq() {
  local description="$1" actual="$2" expected="$3"
  if [[ "${actual}" != "${expected}" ]]; then
    fail "${description}: expected '${expected}', got '${actual}'"
  fi
  pass "${description} (${actual})"
}

assert_contains() {
  local description="$1" haystack="$2" needle="$3"
  if ! grep -Fq -- "${needle}" <<< "${haystack}"; then
    printf '%s\n' "${haystack}" >&2
    fail "${description}: expected output to contain '${needle}'"
  fi
  pass "${description}"
}

assert_match() {
  local description="$1" actual="$2" pattern="$3"
  if ! grep -Eq -- "${pattern}" <<< "${actual}"; then
    fail "${description}: output '${actual}' did not match /${pattern}/"
  fi
  pass "${description} (${actual})"
}

start_container() {
  local -n _cid_ref="$1"
  shift
  _cid_ref="$(docker run -d "$@")"
  CONTAINERS+=("${_cid_ref}")
}

test_php_fpm() {
  local image="$1" expected_php_version="${2:-}"
  local user php_minor modules tideways_ri cli_version env_check

  log_section "Smoke testing PHP-FPM Tideways image: ${image}"

  user="$(docker run --rm --entrypoint id "${image}" -un)"
  assert_eq "default user" "${user}" "www-data"

  php_minor="$(docker run --rm --entrypoint php "${image}" -r 'echo PHP_MAJOR_VERSION . "." . PHP_MINOR_VERSION;')"
  if [[ -n "${expected_php_version}" ]]; then
    assert_eq "PHP version" "${php_minor}" "${expected_php_version}"
  else
    pass "PHP version (${php_minor})"
  fi

  modules="$(docker run --rm --entrypoint php "${image}" -m)"
  assert_contains "tideways module loaded" "${modules}" "tideways"

  tideways_ri="$(docker run --rm --entrypoint php "${image}" --ri tideways)"
  assert_contains "dynamic_tracepoints.enable_web=On" "${tideways_ri}" "tideways.dynamic_tracepoints.enable_web => On"
  assert_contains "dynamic_tracepoints.enable_cli=On" "${tideways_ri}" "tideways.dynamic_tracepoints.enable_cli => On"
  assert_contains "dynamic_tracepoints.update_interval_seconds=30" "${tideways_ri}" "tideways.dynamic_tracepoints.update_interval_seconds => 30"
  assert_contains "features.redis_keys=On" "${tideways_ri}" "tideways.features.redis_keys => On"

  cli_version="$(docker run --rm --entrypoint tideways "${image}" version)"
  assert_match "tideways CLI executable" "${cli_version}" '^[0-9]+\.[0-9]+\.[0-9]+'

  env_check="$(docker run --rm --entrypoint sh "${image}" -c 'printf "%s|%s|%s" "$TIDEWAYS_SERVICE" "$TIDEWAYS_SAMPLERATE" "$TIDEWAYS_CONNECTION"')"
  assert_eq "default env vars" "${env_check}" "app|25|tcp://tideways-daemon:9135"

  docker run --rm --entrypoint php-fpm "${image}" -t >/dev/null 2>&1
  pass "php-fpm -t"

  local image_meta
  image_meta="$(docker image inspect "${image}" --format '{{json .Config.Entrypoint}}|{{json .Config.Cmd}}')"
  assert_eq "entrypoint and cmd" "${image_meta}" '["tideways-entrypoint"]|["php-fpm"]'

  local import_warn
  import_warn="$(docker run --rm \
    -e TIDEWAYS_CLI_TOKEN=invalid-test-token \
    -e TIDEWAYS_CLI_ENDPOINT=http://127.0.0.1:1 \
    "${image}" php -r 'echo "entrypoint-ok";' 2>&1)"
  assert_contains "entrypoint warns on failed token import" "${import_warn}" "WARNING: Failed to import Tideways CLI token"
  assert_contains "entrypoint continues to command after failed token import" "${import_warn}" "entrypoint-ok"
}

wait_for_nginx() {
  local container="$1" port="$2"
  local attempt
  for attempt in $(seq 1 30); do
    if curl -sS -o /dev/null "http://127.0.0.1:${port}/502.html" 2>/dev/null; then
      return 0
    fi
    if ! docker inspect -f '{{.State.Running}}' "${container}" 2>/dev/null | grep -qx true; then
      docker logs "${container}" >&2 || true
      fail "Nginx container ${container} exited unexpectedly"
    fi
    sleep 0.2
  done

  docker logs "${container}" >&2 || true
  fail "Timed out waiting for nginx container ${container} on port ${port}"
}

start_nginx_instance() {
  local -n _port_ref="$1"
  local label="$2" image="$3"
  shift 3

  local cid
  start_container cid -p 127.0.0.1::80 "$@" "${image}"
  _port_ref="$(docker port "${cid}" 80/tcp | head -n 1 | awk -F: '{print $NF}')"
  wait_for_nginx "${cid}" "${_port_ref}"

  docker exec "${cid}" nginx -t >/dev/null 2>&1
  pass "nginx -t (${label})"
}

assert_nginx_routing() {
  local port="$1" label="$2" path="$3" expected_profiler="$4" expected_backend="$5"
  shift 5

  local headers profiler backend
  headers="$(curl -sS -D - -o /dev/null "$@" "http://127.0.0.1:${port}${path}" | tr -d '\r')"
  profiler="$(awk -F': ' 'tolower($1)=="x-profiler-type"{print $2}' <<< "${headers}" | tail -n 1)"
  backend="$(awk -F': ' 'tolower($1)=="x-fastcgi-backend"{print $2}' <<< "${headers}" | tail -n 1)"

  assert_eq "${label} (X-Profiler-Type)" "${profiler}" "${expected_profiler}"
  assert_eq "${label} (X-Fastcgi-Backend)" "${backend}" "${expected_backend}"
}

test_nginx() {
  local image="$1"
  local port_default port_apm

  log_section "Smoke testing Nginx image: ${image}"

  start_nginx_instance port_default "default" "${image}"
  assert_nginx_routing "${port_default}" "default request" "/502.html" "" "php-fpm:9000"
  assert_nginx_routing "${port_default}" "tideways cookie" "/502.html" "tideways" "php-tideways:9000" \
    -H "Cookie: TIDEWAYS_SESSION=test-session"
  assert_nginx_routing "${port_default}" "tideways header" "/502.html" "tideways" "php-tideways:9000" \
    -H "X-Tideways-Profiler: test-header"
  assert_nginx_routing "${port_default}" "blackfire header" "/502.html" "blackfire" "php-blackfire:9000" \
    -H "X-Blackfire-Query: test-query"
  assert_nginx_routing "${port_default}" "spx cookie" "/502.html" "spx" "php-spx:9000" \
    -H "Cookie: SPX_ENABLED=1"
  assert_nginx_routing "${port_default}" "xdebug cookie" "/502.html" "" "php-debug:9000" \
    -H "Cookie: XDEBUG_SESSION=PHPSTORM"
  assert_nginx_routing "${port_default}" "xdebug query arg" "/502.html?XDEBUG_SESSION_START=PHPSTORM" "" "php-debug:9000"
  assert_nginx_routing "${port_default}" "xdebug overrides tideways" "/502.html" "tideways" "php-debug:9000" \
    -H "Cookie: TIDEWAYS_SESSION=test-session; XDEBUG_SESSION=PHPSTORM"

  start_nginx_instance port_apm "NGINX_APM=tideways" "${image}" -e NGINX_APM=tideways
  assert_nginx_routing "${port_apm}" "NGINX_APM=tideways normal path" "/502.html" "tideways" "php-tideways:9000"
  assert_nginx_routing "${port_apm}" "NGINX_APM=tideways skips /static/" "/static/test.js" "" "php-fpm:9000"
  assert_nginx_routing "${port_apm}" "NGINX_APM=tideways skips /media/" "/media/test.png" "" "php-fpm:9000"
}

main() {
  if [[ $# -lt 2 ]]; then
    echo "Usage:" >&2
    echo "  $0 php-fpm <image> [expected_php_minor]" >&2
    echo "  $0 nginx <image>" >&2
    exit 1
  fi

  local type="$1" image="$2" expected_php_version="${3:-}"
  case "${type}" in
    php-fpm)
      test_php_fpm "${image}" "${expected_php_version}"
      ;;
    nginx)
      test_nginx "${image}"
      ;;
    *)
      fail "Unknown image type '${type}' (expected php-fpm or nginx)"
      ;;
  esac
}

main "$@"
