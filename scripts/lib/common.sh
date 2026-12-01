# Shared Bash utilities for warden-extra-images scripts.
# Sourced by scripts/discover-*.sh.

log_error() {
  if [[ "${GITHUB_ACTIONS:-false}" == "true" ]]; then
    printf '::error::%s\n' "$1" >&2
  else
    printf 'ERROR: %s\n' "$1" >&2
  fi
}

die() {
  log_error "$1"
  exit 1
}

trim() {
  local value="$1"
  value="${value#"${value%%[![:space:]]*}"}"
  value="${value%"${value##*[![:space:]]}"}"
  printf '%s' "${value}"
}

fetch_url() {
  curl -fsSL --retry 3 --retry-delay 2 --retry-all-errors "$@"
}

write_github_output() {
  local key="$1" value="$2"
  if [[ -z "${GITHUB_OUTPUT:-}" ]]; then
    die "GITHUB_OUTPUT is not set while --github-output was requested."
  fi
  printf '%s=%s\n' "${key}" "${value}" >> "${GITHUB_OUTPUT}"
}

parse_discovery_args() {
  WRITE_GITHUB_OUTPUT=false
  while [[ $# -gt 0 ]]; do
    case "$1" in
      --github-output)
        WRITE_GITHUB_OUTPUT=true
        shift
        ;;
      *)
        die "Unknown argument: $1"
        ;;
    esac
  done
}

version_to_key() {
  local ver="$1"
  local major minor
  if [[ ! "${ver}" =~ ^([0-9]+)\.([0-9]+)$ ]]; then
    die "Invalid major.minor version '${ver}'."
  fi
  major="${BASH_REMATCH[1]}"
  minor="${BASH_REMATCH[2]}"
  printf '%d' $(( 10#${major} * 1000 + 10#${minor} ))
}

# Lists all tags for an OCI repository on ghcr.io, following Link pagination headers.
list_ghcr_tags() (
  local repo="$1"
  local token headers_file body_file next_path link_header

  token="$(fetch_url "https://ghcr.io/token?service=ghcr.io&scope=repository:${repo}:pull" \
    | jq -er '.token')"

  headers_file="$(mktemp)"
  body_file="$(mktemp)"
  trap 'rm -f "${headers_file}" "${body_file}"' EXIT

  next_path="/v2/${repo}/tags/list?n=1000"

  while [[ -n "${next_path}" ]]; do
    fetch_url \
      -D "${headers_file}" \
      -o "${body_file}" \
      -H "Authorization: Bearer ${token}" \
      "https://ghcr.io${next_path}"

    jq -r '.tags // [] | .[]' "${body_file}"

    link_header="$(grep -i '^link:' "${headers_file}" | tr -d '\r' || true)"
    if [[ "${link_header}" =~ \<([^>]+)\>\;[[:space:]]*rel=\"next\" ]]; then
      next_path="${BASH_REMATCH[1]}"
    else
      next_path=""
    fi
  done | sort -uV
)

# Resolves major.minor versions from discovered GHCR tags, supporting comma-separated overrides,
# optional tag suffix (e.g. "-magento2"), and optional minimum version filter.
resolve_versions_from_tags() {
  local source_repo="$1"
  local discovered_tags="$2"
  local override_csv="${3:-}"
  local tag_suffix="${4:-}"
  local min_version="${5:-}"

  local matches=()
  local min_key=0
  if [[ -n "${min_version}" ]]; then
    min_key="$(version_to_key "${min_version}")"
  fi

  if [[ -n "${override_csv}" ]]; then
    local requested=() raw_ver ver expected_tag
    IFS=',' read -ra requested <<< "${override_csv}"
    for raw_ver in "${requested[@]}"; do
      ver="$(trim "${raw_ver}")"
      [[ -z "${ver}" ]] && continue
      expected_tag="${ver}${tag_suffix}"
      if ! grep -Fqx -- "${expected_tag}" <<< "${discovered_tags}"; then
        die "Requested tag ${source_repo}:${expected_tag} not found in ghcr.io."
      fi
      matches+=("${ver}")
    done
  else
    local tag ver
    while IFS= read -r tag; do
      [[ "${tag}" == *"${tag_suffix}" ]] || continue
      ver="${tag%"${tag_suffix}"}"
      if [[ "${ver}" =~ ^[0-9]+\.[0-9]+$ ]] && (( $(version_to_key "${ver}") >= min_key )); then
        matches+=("${ver}")
      fi
    done <<< "${discovered_tags}"
  fi

  if [[ ${#matches[@]} -eq 0 ]]; then
    die "No matching versions found in ${source_repo} (suffix='${tag_suffix}', min='${min_version:-none}')."
  fi

  printf '%s\n' "${matches[@]}" | sort -uV
}
