#!/usr/bin/env bash

set -euo pipefail

script_name="$(basename "$0")"
script_dir="$(cd "$(dirname "$0")" && pwd)"
repo_dir="$(cd "${script_dir}/.." && pwd)"
firewall_rule="integration4-allow-http-https"

usage() {
  cat <<EOF
Usage: ${script_name} [--help]

Create or reuse the firewall rule that allows public HTTP and HTTPS traffic.

The rule allows:
  - tcp:80
  - tcp:443

The rule applies to VMs with network tag:
  - network_tag from .env
EOF
}

log() {
  printf '[setup-firewall] %s\n' "$*"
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

firewall_rule_exists() {
  gcloud compute firewall-rules describe "${firewall_rule}" \
    --project="${project_id}" \
    >/dev/null 2>&1
}

ensure_firewall_rule() {
  if firewall_rule_exists; then
    log "Firewall rule ${firewall_rule} already exists"
  else
    gcloud compute firewall-rules create "${firewall_rule}" \
      --project="${project_id}" \
      --allow="tcp:80,tcp:443" \
      --target-tags="${network_tag}" \
      --source-ranges="0.0.0.0/0" \
      --description="Allow public HTTP and HTTPS traffic to Integration 4 VM" \
      || fail "Could not create firewall rule '${firewall_rule}'"

    log "Created firewall rule ${firewall_rule}"
  fi
}

main() {
  validate_arguments "$@"
  check_dependency "gcloud"
  load_env
  ensure_firewall_rule
}

main "$@"
