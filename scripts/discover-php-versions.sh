#!/usr/bin/env bash
set -euo pipefail

# Discovers Magento 2 PHP-FPM tags >= MIN_PHP_VERSION from ghcr.io/wardenenv/php-fpm
# and resolves current Tideways PHP extension and CLI versions.
#
# Usage:
#   ./scripts/discover-php-versions.sh [--github-output]

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=lib/common.sh
source "${SCRIPT_DIR}/lib/common.sh"

MIN_PHP_VERSION="${MIN_PHP_VERSION:-8.3}"
IMAGE_VARIANT="${IMAGE_VARIANT:-magento2}"
SOURCE_REPO="${SOURCE_REPO:-wardenenv/php-fpm}"
PHP_VERSIONS_OVERRIDE="${PHP_VERSIONS_OVERRIDE:-}"
TIDEWAYS_VERSION_OVERRIDE="${TIDEWAYS_VERSION_OVERRIDE:-}"
TIDEWAYS_CLI_VERSION_OVERRIDE="${TIDEWAYS_CLI_VERSION_OVERRIDE:-}"

main() {
  parse_discovery_args "$@"

  local tideways_api_json="" tideways_version="${TIDEWAYS_VERSION_OVERRIDE}" tideways_cli_version="${TIDEWAYS_CLI_VERSION_OVERRIDE}"
  if [[ -z "${tideways_version}" || -z "${tideways_cli_version}" ]]; then
    tideways_api_json="$(fetch_url "https://app.tideways.io/api/current-versions")"
    tideways_version="${tideways_version:-$(jq -er '.php.version' <<< "${tideways_api_json}")}"
    tideways_cli_version="${tideways_cli_version:-$(jq -er '.cli.version' <<< "${tideways_api_json}")}"
  fi

  local discovered_tags versions matrix_json
  discovered_tags="$(list_ghcr_tags "${SOURCE_REPO}")"
  versions="$(resolve_versions_from_tags \
    "${SOURCE_REPO}" \
    "${discovered_tags}" \
    "${PHP_VERSIONS_OVERRIDE}" \
    "-${IMAGE_VARIANT}" \
    "${MIN_PHP_VERSION}")"

  matrix_json="$(jq -Rc \
    --arg variant "${IMAGE_VARIANT}" \
    --arg tw "${tideways_version}" \
    --arg cli "${tideways_cli_version}" \
    '{
      php_version: .,
      variant: $variant,
      source_tag: (. + "-" + $variant),
      target_tag: (. + "-" + $variant + "-tideways"),
      tideways_version: $tw,
      tideways_cli_version: $cli
    }' <<< "${versions}" | jq -cs '.')"

  if [[ "${WRITE_GITHUB_OUTPUT}" == "true" ]]; then
    write_github_output "tideways_version" "${tideways_version}"
    write_github_output "tideways_cli_version" "${tideways_cli_version}"
    write_github_output "matrix" "${matrix_json}"
  fi

  jq -n \
    --arg tideways_version "${tideways_version}" \
    --arg tideways_cli_version "${tideways_cli_version}" \
    --argjson matrix "${matrix_json}" \
    '{
      tideways_version: $tideways_version,
      tideways_cli_version: $tideways_cli_version,
      matrix: $matrix
    }'
}

main "$@"
