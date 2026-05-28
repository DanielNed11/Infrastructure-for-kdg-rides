#!/usr/bin/env bash

set -euo pipefail

script_name="$(basename "$0")"
script_dir="$(cd "$(dirname "$0")" && pwd)"
repo_dir="$(cd "${script_dir}/.." && pwd)"

address_name="integration4-address"
static_ip=""

usage() {
  cat <<EOF
Usage: ${script_name} [--help]

Update the DuckDNS domain from .env to point to the reserved Google Cloud static IP.

Required environment variables:
  duckdns_token

The static IP is read from:
  project: project_id from .env
  region: region from .env
  address: ${address_name}
EOF
}

log() {
  printf '[%s] %s\n' "${script_name}" "$*"
}

fail() {
  printf '[%s] ERROR: %s\n' "${script_name}" "$*" >&2
  exit 1
}

check_dependency() {
  local command_name="$1"

  command -v "${command_name}" >/dev/null 2>&1 \
    || fail "Required command '${command_name}' is not installed"
}

load_env() {
  "${script_dir}/check-env.sh"

  # shellcheck disable=SC1091
  source "${repo_dir}/.env"
}

validate_arguments() {
  if [[ "$#" -eq 0 ]]; then
    return 0
  fi

  if [[ "$#" -eq 1 && "$1" == "--help" ]]; then
    usage
    exit 0
  fi

  usage >&2
  fail "Unsupported arguments: $*"
}

update_dns() {
  local response
  local update_url

  update_url="https://www.duckdns.org/update?domains=${duckdns_domain}&token=${duckdns_token}&ip=${static_ip}"

  response="$(curl -fsS "${update_url}")" \
    || fail "Could not call DuckDNS update API"

  if [[ "${response}" != "OK" ]]; then
    fail "DuckDNS update failed. Response: ${response}"
  fi

  log "DuckDNS updated ${duckdns_domain}.duckdns.org to ${static_ip}"
}

read_static_ip() {
  static_ip="$(gcloud compute addresses describe "${address_name}" \
    --region="${region}" \
    --project="${project_id}" \
    --format="value(address)")" \
    || fail "Could not read static IP '${address_name}'"

  [[ -n "${static_ip}" ]] || fail "Static IP '${address_name}' has no address"
}

main() {
  validate_arguments "$@"
  check_dependency gcloud
  check_dependency curl
  load_env
  read_static_ip
  update_dns
}

main "$@"
