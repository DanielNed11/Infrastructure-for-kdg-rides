#!/usr/bin/env bash

set -euo pipefail

script_name="$(basename "$0")"
script_dir="$(cd "$(dirname "$0")" && pwd)"
repo_dir="$(cd "${script_dir}/.." && pwd)"
env_file="${repo_dir}/.env"

required_vars=(
  project_id
  region
  zone
  vm_name
  machine_type
  image_project
  image_family
  boot_disk_size
  network_tag
  ssh_user
  duckdns_domain
  duckdns_token
  full_domain
  letsencrypt_email
  db_instance_name
  db_version
  db_tier
  db_name
  db_user
  db_password
  gcs_bucket_name
  gcs_bucket_location
  app_service_account_name
)

usage() {
  cat <<EOF
Usage: ${script_name} [--help]

Validate the .env file used by the infrastructure scripts.

The script checks that required variables exist and are not empty.
It does not print secret values.
EOF
}

log() {
  printf '[%s] %s\n' "${script_name}" "$*"
}

fail() {
  printf '[%s] ERROR: %s\n' "${script_name}" "$*" >&2
  exit 1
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

load_env() {
  [[ -f "${env_file}" ]] || fail "Could not find .env at ${env_file}"

  # shellcheck disable=SC1090
  source "${env_file}"

  log "Found .env"
}

validate_required_vars() {
  local var_name

  for var_name in "${required_vars[@]}"; do
    if [[ -z "${!var_name:-}" ]]; then
      fail "${var_name} is missing or empty"
    fi

    log "${var_name} is set"
  done
}

main() {
  validate_arguments "$@"
  load_env
  validate_required_vars
  log ".env is good"
}

main "$@"
