#!/usr/bin/env bash

set -euo pipefail

script_name="$(basename "$0")"
script_dir="$(cd "$(dirname "$0")" && pwd)"
repo_dir="$(cd "${script_dir}/.." && pwd)"

usage() {
  cat <<EOF
Usage: ${script_name} [--help]

Create or reuse a private Google Cloud Storage bucket for uploaded images.

The script:
  - creates the configured bucket if it does not exist
  - reuses the bucket if it already exists
  - enables uniform bucket-level access for IAM-based permissions
  - enforces public access prevention so objects cannot be made public accidentally

Required .env variables:
  project_id
  gcs_bucket_name
  gcs_bucket_location
  app_service_account_name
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

ensure_bucket() {
  local bucket_uri="gs://${gcs_bucket_name}"

  if gcloud storage buckets describe "${bucket_uri}" \
    --project="${project_id}" >/dev/null 2>&1 ; then
    log "Bucket already exists"
  else
    log "Creating bucket..."
    gcloud storage buckets create "${bucket_uri}" \
      --project="${project_id}" \
      --location="${gcs_bucket_location}" \
      --uniform-bucket-level-access \
      --public-access-prevention
  fi
}

grant_bucket_access() {
  local bucket_uri="gs://${gcs_bucket_name}"
  local app_service_account_email="${app_service_account_name}@${project_id}.iam.gserviceaccount.com"

  gcloud storage buckets add-iam-policy-binding "${bucket_uri}" \
    --project="${project_id}" \
    --member="serviceAccount:${app_service_account_email}" \
    --role="roles/storage.objectAdmin"
}

main() {
  validate_arguments "$@"
  check_dependency gcloud
  load_env
  ensure_bucket
  grant_bucket_access
}

main "$@"