#!/usr/bin/env bash

set -euo pipefail

script_name="$(basename "$0")"
script_dir="$(cd "$(dirname "$0")" && pwd)"
repo_dir="$(cd "${script_dir}/.." && pwd)"

usage() {
  cat <<EOF
Usage: ${script_name} [--help]

Set up Docker on the VM configured in .env for Integration 4.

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

ssh_target() {
  printf '%s@%s' "${ssh_user}" "${vm_name}"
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

install_docker() {
  gcloud compute ssh "$(ssh_target)" \
    --zone="${zone}" \
    --project="${project_id}" \
    --command="
      sudo dnf -y install dnf-plugins-core &&
      sudo dnf config-manager --add-repo https://download.docker.com/linux/centos/docker-ce.repo &&
      sudo dnf install -y docker-ce docker-ce-cli containerd.io docker-buildx-plugin docker-compose-plugin &&
      sudo systemctl enable docker &&
      sudo systemctl start docker &&
      sudo docker version &&
      sudo docker compose version
    " \
  || fail "Failed to install Docker"

  log "Docker installed"
}

main() {
  validate_arguments "$@"
  check_dependency "gcloud"
  load_env
  install_docker
}

main "$@"
