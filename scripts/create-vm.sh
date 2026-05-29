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

Create or reuse the Google Compute Engine VM for the Integration 4 deployment.

The script creates or reuses:
  - static IP: ${address_name}
  - VM, zone, machine type, image, and network tag from .env
EOF
}

log() {
  printf '[create-vm] %s\n' "$*"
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

static_ip_exists() {
  gcloud compute addresses describe "${address_name}" \
    --region="${region}" \
    --project="${project_id}" \
    >/dev/null 2>&1
}

vm_exists() {
  gcloud compute instances describe "${vm_name}" \
    --zone="${zone}" \
    --project="${project_id}" \
    >/dev/null 2>&1
}

static_ip_create() {
  gcloud compute addresses create "${address_name}" \
    --project="${project_id}" \
    --region="${region}" \
    || fail "Could not create static IP '${address_name}'"
}

vm_create() {
  gcloud compute instances create "${vm_name}" \
    --project="${project_id}" \
    --zone="${zone}" \
    --machine-type="${machine_type}" \
    --image-family="${image_family}" \
    --image-project="${image_project}" \
    --boot-disk-size="${boot_disk_size}" \
    --address="${static_ip}" \
    --tags="${network_tag}" \
    --service-account="${app_service_account_name}@${project_id}.iam.gserviceaccount.com" \
    --scopes=cloud-platform \
    || fail "Could not create VM '${vm_name}'"
}

ensure_static_ip() {
  if static_ip_exists; then
    log "Static IP ${address_name} already exists"
  else
    static_ip_create
    log "Created static IP ${address_name}"
  fi

  static_ip="$(gcloud compute addresses describe "${address_name}" \
    --project="${project_id}" \
    --region="${region}" \
    --format="value(address)")" || fail "Could not read static IP"

  [[ -n "${static_ip}" ]] || fail "Static IP '${address_name}' has no address"
}

ensure_vm() {
  if vm_exists; then
    log "VM ${vm_name} already exists"
  else
    vm_create
    log "Created VM ${vm_name}"
  fi
}

ensure_app_service_account() {
  local app_service_account_email="${app_service_account_name}@${project_id}.iam.gserviceaccount.com"

  if gcloud iam service-accounts describe "${app_service_account_email}" \
    --project="${project_id}" >/dev/null 2>&1; then
    log "Service account ${app_service_account_email} already exists"
  else
    gcloud iam service-accounts create "${app_service_account_name}" \
      --project="${project_id}" \
      --display-name="Integration 4 app VM service account"
      log "Created service account ${app_service_account_email}"
  fi
}

main() {
  validate_arguments "$@"
  check_dependency "gcloud"
  load_env
  ensure_app_service_account
  ensure_static_ip
  ensure_vm
  log "VM external IP: ${static_ip}"
}

main "$@"
