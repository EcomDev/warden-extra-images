#!/usr/bin/env bash
set -euo pipefail

# Discovers Nginx major.minor tags from ghcr.io/wardenenv/nginx.
#
# Usage:
#   ./scripts/discover-nginx-versions.sh [--github-output]

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=lib/common.sh
source "${SCRIPT_DIR}/lib/common.sh"

SOURCE_REPO="${SOURCE_REPO:-wardenenv/nginx}"
NGINX_VERSIONS_OVERRIDE="${NGINX_VERSIONS_OVERRIDE:-}"

main() {
  parse_discovery_args "$@"

  local discovered_tags versions matrix_json
  discovered_tags="$(list_ghcr_tags "${SOURCE_REPO}")"
  versions="$(resolve_versions_from_tags \
    "${SOURCE_REPO}" \
    "${discovered_tags}" \
    "${NGINX_VERSIONS_OVERRIDE}")"

  matrix_json="$(jq -Rc '{ nginx_version: . }' <<< "${versions}" | jq -cs '.')"

  if [[ "${WRITE_GITHUB_OUTPUT}" == "true" ]]; then
    write_github_output "matrix" "${matrix_json}"
  fi

  jq -n --argjson matrix "${matrix_json}" '{ matrix: $matrix }'
}

main "$@"
