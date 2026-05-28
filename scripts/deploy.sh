#!/usr/bin/env bash
set -euo pipefail

script_name="$(basename "$0")"

script_dir="$(cd "$(dirname "$0")" && pwd)"
repo_dir="$(cd "${script_dir}/.." && pwd)"
env_file="${repo_dir}/.env"
rollout_script="${script_dir}/rollout-remote.sh"

gcp_service_account_key="${GCP_SERVICE_ACCOUNT_KEY:-}"
backend_image="${CI_REGISTRY_IMAGE:-registry.gitlab.com/kdg-ti/integration-4/2025-2026/team-15/spring-backend}"
image_to_deploy="${backend_image}:latest"

container_a="${APP_CONTAINER_A:-kdgrides-a}"
container_b="${APP_CONTAINER_B:-kdgrides-b}"
port_a="${APP_PORT_A:-8081}"
port_b="${APP_PORT_B:-8082}"
container_port="${APP_CONTAINER_PORT:-8080}"
health_path="${APP_HEALTH_PATH:-/}"
db_port="${DB_PORT:-5432}"
sql_ip=""

runtime_env_file=""
registry_password_file=""

usage() {
  cat <<EOF
Usage: ${script_name} [--help]

Rolling deploy the backend image to two Docker containers behind Nginx.

Required pipeline variables:
  CI_REGISTRY           Provided by GitLab
  CI_REGISTRY_IMAGE     Provided by GitLab. Falls back to the team backend image.
  CI_REGISTRY_USER      Provided by GitLab
  CI_REGISTRY_PASSWORD  Provided by GitLab
  GOOGLE_CLIENT_ID      Backend runtime variable
  GOOGLE_CLIENT_SECRET  Backend runtime variable

Optional variables:
  GCP_SERVICE_ACCOUNT_KEY
                        GitLab File variable with a GCP service account key.
                        If omitted, existing gcloud credentials are used.
  APP_PORT_A            Host port for ${container_a}. Default: ${port_a}
  APP_PORT_B            Host port for ${container_b}. Default: ${port_b}
  APP_HEALTH_PATH       Local app health path. Default: ${health_path}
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

  # shellcheck disable=SC1090
  source "${env_file}"

  gcp_service_account_key="${GCP_SERVICE_ACCOUNT_KEY:-${gcp_service_account_key}}"
  backend_image="${CI_REGISTRY_IMAGE:-${backend_image}}"
  image_to_deploy="${backend_image}:latest"
  container_a="${APP_CONTAINER_A:-${container_a}}"
  container_b="${APP_CONTAINER_B:-${container_b}}"
  port_a="${APP_PORT_A:-${port_a}}"
  port_b="${APP_PORT_B:-${port_b}}"
  container_port="${APP_CONTAINER_PORT:-${app_port:-${container_port}}}"
  health_path="${APP_HEALTH_PATH:-${health_path}}"
  db_port="${DB_PORT:-${db_port}}"
}

validate_required_env() {
  [[ -f "${rollout_script}" ]] || fail "Could not find ${rollout_script}"
  [[ -n "${CI_REGISTRY:-}" ]] || fail "CI_REGISTRY is not set"
  [[ -n "${CI_REGISTRY_USER:-}" ]] || fail "CI_REGISTRY_USER is not set"
  [[ -n "${CI_REGISTRY_PASSWORD:-}" ]] || fail "CI_REGISTRY_PASSWORD is not set"
  [[ -n "${GOOGLE_CLIENT_ID:-}" ]] || fail "GOOGLE_CLIENT_ID is not set"
  [[ -n "${GOOGLE_CLIENT_SECRET:-}" ]] || fail "GOOGLE_CLIENT_SECRET is not set"
}

authenticate_gcloud() {
  if [[ -n "${gcp_service_account_key}" ]]; then
    [[ -f "${gcp_service_account_key}" ]] \
      || fail "GCP_SERVICE_ACCOUNT_KEY must point to a readable file"

    gcloud auth activate-service-account \
      --key-file="${gcp_service_account_key}" \
      >/dev/null
  else
    log "GCP_SERVICE_ACCOUNT_KEY is not set; using existing gcloud credentials"
  fi

  gcloud config set project "${project_id}" >/dev/null
}

get_sql_ip() {
  gcloud sql instances describe "${db_instance_name}" \
    --project="${project_id}" \
    --format="value(ipAddresses[0].ipAddress)"
}

remote_target() {
  if [[ -n "${ssh_user:-}" ]]; then
    printf '%s@%s' "${ssh_user}" "${vm_name}"
  else
    printf '%s' "${vm_name}"
  fi
}

write_env_var() {
  local output_file="$1"
  local var_name="$2"
  local var_value="${!var_name:-}"

  if [[ -n "${var_value}" ]]; then
    printf '%s=%s\n' "${var_name}" "${var_value}" >>"${output_file}"
  fi
}

create_runtime_env_file() {
  local output_file="$1"
  local datasource_url="jdbc:postgresql://${sql_ip}:${db_port}/${db_name}"

  : >"${output_file}"

  write_env_var "${output_file}" GOOGLE_CLIENT_ID
  write_env_var "${output_file}" GOOGLE_CLIENT_SECRET
  write_env_var "${output_file}" ORS_API_KEY
  write_env_var "${output_file}" GOOGLE_MAP_ID
  write_env_var "${output_file}" GOOGLE_MAPS_API_KEY
  write_env_var "${output_file}" DE_LIJN_API_KEY
  write_env_var "${output_file}" APP_BASE_URL

  {
    printf 'SPRING_PROFILES_ACTIVE=production\n'
    printf 'SPRING_DATASOURCE_URL=%s\n' "${datasource_url}"
    printf 'SPRING_DATASOURCE_USERNAME=%s\n' "${db_user}"
    printf 'SPRING_DATASOURCE_PASSWORD=%s\n' "${db_password}"
  } >>"${output_file}"
}

prepare_temp_files() {
  runtime_env_file="$(mktemp)"
  registry_password_file="$(mktemp)"

  chmod 600 "${runtime_env_file}" "${registry_password_file}"
}

cleanup() {
  if [[ -n "${runtime_env_file}" ]]; then
    rm -f "${runtime_env_file}"
  fi

  if [[ -n "${registry_password_file}" ]]; then
    rm -f "${registry_password_file}"
  fi
}

upload_files() {
  local remote

  remote="$(remote_target)"

  gcloud compute scp "${runtime_env_file}" "${remote}:/tmp/kdgrides-app.env" \
    --zone="${zone}" \
    --project="${project_id}" \
    --quiet

  gcloud compute scp "${registry_password_file}" "${remote}:/tmp/kdgrides-registry-password" \
    --zone="${zone}" \
    --project="${project_id}" \
    --quiet

  gcloud compute scp "${rollout_script}" "${remote}:/tmp/kdgrides-rollout.sh" \
    --zone="${zone}" \
    --project="${project_id}" \
    --quiet
}

run_remote_deploy() {
  local remote

  remote="$(remote_target)"

  gcloud compute ssh "${remote}" \
    --zone="${zone}" \
    --project="${project_id}" \
    --quiet \
    --command="sudo bash /tmp/kdgrides-rollout.sh '${image_to_deploy}' '${CI_REGISTRY}' '${CI_REGISTRY_USER}' '${container_port}' '${container_a}' '${port_a}' '${container_b}' '${port_b}' '${health_path}'"
}

check_public_site() {
  local public_url="${PUBLIC_HEALTH_URL:-https://${full_domain}/}"

  for attempt in $(seq 1 10); do
    if curl -fsS --max-time 5 "${public_url}" >/dev/null; then
      log "Public health check passed: ${public_url}"
      return 0
    fi
    sleep 3
  done

  fail "Public health check failed: ${public_url}"
}

main() {
  validate_arguments "$@"
  check_dependency gcloud
  check_dependency curl
  check_dependency mktemp
  load_env
  validate_required_env
  authenticate_gcloud

  sql_ip="$(get_sql_ip)" || fail "Could not read Cloud SQL IP"
  [[ -n "${sql_ip}" ]] || fail "Cloud SQL IP is empty"

  prepare_temp_files
  trap cleanup EXIT

  create_runtime_env_file "${runtime_env_file}"
  printf '%s' "${CI_REGISTRY_PASSWORD}" >"${registry_password_file}"

  upload_files
  run_remote_deploy
  check_public_site

  log "Deployment complete"
}

main "$@"
