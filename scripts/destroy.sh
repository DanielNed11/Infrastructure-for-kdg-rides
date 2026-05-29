#!/usr/bin/env bash

set -euo pipefail

script_name="$(basename "$0")"
script_dir="$(cd "$(dirname "$0")" && pwd)"
repo_dir="$(cd "${script_dir}/.." && pwd)"

address_name="integration4-address"
firewall_rule="integration4-allow-http-https"

usage() {
  cat <<EOF
Usage: ${script_name} [--help]

Delete the VM, HTTP/HTTPS firewall rule, Cloud SQL, Google Cloud Storage, and static IP.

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
  "${script_dir}/check-env.sh"

  # shellcheck disable=SC1091
  source "${repo_dir}/.env"
}

delete_vm() {
  if gcloud compute instances describe "${vm_name}" \
    --zone="${zone}" \
    --project="${project_id}" \
    >/dev/null 2>&1; then
    gcloud compute instances delete "${vm_name}" \
      --zone="${zone}" \
      --project="${project_id}" \
      --quiet
    log "Deleted VM ${vm_name}"
  else
    log "VM ${vm_name} does not exist"
  fi
}

delete_firewall_rule() {
  if gcloud compute firewall-rules describe "${firewall_rule}" \
    --project="${project_id}" \
    >/dev/null 2>&1; then
    gcloud compute firewall-rules delete "${firewall_rule}" \
      --project="${project_id}" \
      --quiet
    log "Deleted firewall rule ${firewall_rule}"
  else
    log "Firewall rule ${firewall_rule} does not exist"
  fi
}

delete_static_ip() {
  if gcloud compute addresses describe "${address_name}" \
    --region="${region}" \
    --project="${project_id}" \
    >/dev/null 2>&1; then
    gcloud compute addresses delete "${address_name}" \
      --region="${region}" \
      --project="${project_id}" \
      --quiet
    log "Deleted static IP ${address_name}"
  else
    log "Static IP ${address_name} does not exist"
  fi
}

delete_cloud_sql() {

  if gcloud sql instances describe "${db_instance_name}" \
    --project="${project_id}" \
    >/dev/null 2>&1; then
    gcloud sql instances delete "${db_instance_name}" \
      --project="${project_id}" \
      --quiet
    log "Deleted Cloud SQL instance ${db_instance_name}"
  else
    log "Cloud SQL instance ${db_instance_name} does not exist"
  fi
}

delete_gcs_bucket() {
  local bucket_uri="gs://${gcs_bucket_name}"

  if gcloud storage buckets describe "${bucket_uri}" \
    --project="${project_id}" \
    >/dev/null 2>&1; then
    gcloud storage rm --recursive "${bucket_uri}" \
      --project="${project_id}" \
      --quiet
    log "Deleted GCS bucket ${bucket_uri}"
  else
    log "GCS bucket ${bucket_uri} does not exist"
  fi
}

main() {
  validate_arguments "$@"
  check_dependency gcloud
  load_env
  delete_vm
  delete_firewall_rule
  delete_static_ip
  delete_cloud_sql
  delete_gcs_bucket
  log "Destroy complete"
}

main "$@"
