#!/usr/bin/env bash

set -euo pipefail

script_name="$(basename "$0")"
script_dir="$(cd "$(dirname "$0")" && pwd)"
repo_dir="$(cd "${script_dir}/.." && pwd)"

db_port="5432"
storage_size="10GB"

usage() {
  cat <<EOF
Usage: ${script_name} [--help]

Create or reuse a Google Cloud SQL PostgreSQL instance for the app.

The script:
  - reads the VM external IP
  - creates or reuses the Cloud SQL instance
  - restricts Cloud SQL access to the VM IP only
  - creates or reuses the database
  - creates or updates the database user password
  - installs the PostgreSQL client on the VM
  - tests the database connection from the VM

Required .env variables:
  db_instance_name
  db_name
  db_user
  db_password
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

  ssh_user="${ssh_user:-}"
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

ssh_target() {
  if [[ -n "${ssh_user}" ]]; then
    printf '%s@%s' "${ssh_user}" "${vm_name}"
  else
    printf '%s' "${vm_name}"
  fi
}

run_remote() {
  local remote_command="$1"

  gcloud compute ssh "$(ssh_target)" \
    --zone="${zone}" \
    --project="${project_id}" \
    --command="${remote_command}"
}

get_vm_ip() {
  gcloud compute instances describe "${vm_name}" \
    --zone="${zone}" \
    --project="${project_id}" \
    --format="value(networkInterfaces[0].accessConfigs[0].natIP)"
}

get_sql_ip() {
  gcloud sql instances describe "${db_instance_name}" \
    --project="${project_id}" \
    --format="value(ipAddresses[0].ipAddress)"
}

sql_instance_exists() {
  gcloud sql instances describe "${db_instance_name}" \
    --project="${project_id}" \
    >/dev/null 2>&1
}

database_exists() {
  gcloud sql databases list \
    --project="${project_id}" \
    --instance="${db_instance_name}" \
    --format="value(name)" \
    | grep -Fxq "${db_name}"
}

user_exists() {
  gcloud sql users list \
    --project="${project_id}" \
    --instance="${db_instance_name}" \
    --format="value(name)" \
    | grep -Fxq "${db_user}"
}

create_sql_instance() {
  local vm_ip="$1"

  log "Creating Cloud SQL instance ${db_instance_name}"
  log "This can take several minutes"

  gcloud sql instances create "${db_instance_name}" \
    --project="${project_id}" \
    --database-version="${db_version}" \
    --tier="${db_tier}" \
    --region="${region}" \
    --edition="ENTERPRISE" \
    --storage-size="${storage_size}" \
    --authorized-networks="${vm_ip}/32" \
    || fail "Could not create Cloud SQL instance '${db_instance_name}'"
}

restrict_sql_to_vm_ip() {
  local vm_ip="$1"

  log "Restricting Cloud SQL access to ${vm_ip}/32"

  gcloud sql instances patch "${db_instance_name}" \
    --project="${project_id}" \
    --authorized-networks="${vm_ip}/32" \
    --quiet \
    || fail "Could not update Cloud SQL authorized networks"
}

ensure_sql_instance() {
  local vm_ip="$1"

  if sql_instance_exists; then
    log "Cloud SQL instance ${db_instance_name} already exists"
    restrict_sql_to_vm_ip "${vm_ip}"
  else
    create_sql_instance "${vm_ip}"
  fi
}

ensure_database() {
  if database_exists; then
    log "Database ${db_name} already exists"
  else
    gcloud sql databases create "${db_name}" \
      --project="${project_id}" \
      --instance="${db_instance_name}" \
      || fail "Could not create database '${db_name}'"

    log "Created database ${db_name}"
  fi
}

ensure_user() {
  if user_exists; then
    gcloud sql users set-password "${db_user}" \
      --project="${project_id}" \
      --instance="${db_instance_name}" \
      --password="${db_password}" \
      || fail "Could not update password for database user '${db_user}'"

    log "Updated database user ${db_user}"
  else
    gcloud sql users create "${db_user}" \
      --project="${project_id}" \
      --instance="${db_instance_name}" \
      --password="${db_password}" \
      || fail "Could not create database user '${db_user}'"

    log "Created database user ${db_user}"
  fi
}

install_postgresql_client_on_vm() {
  run_remote "
    set -e
    sudo dnf -y install postgresql
    psql --version
  " || fail "Could not install PostgreSQL client on VM"

  log "PostgreSQL client is available on VM"
}

create_pgpass_on_vm() {
  local sql_ip="$1"

  run_remote "
    set -e
    cat > ~/.pgpass <<'PGPASS'
${sql_ip}:${db_port}:${db_name}:${db_user}:${db_password}
PGPASS
    chmod 600 ~/.pgpass
  " || fail "Could not create .pgpass on VM"

  log "Created .pgpass on VM"
}

test_connection_from_vm() {
  local sql_ip="$1"

  run_remote "
    set -e
    psql \
      --host='${sql_ip}' \
      --port='${db_port}' \
      --username='${db_user}' \
      --dbname='${db_name}' \
      --command='SELECT current_database(), current_user;'
  " || fail "Could not connect from VM to Cloud SQL"

  log "VM can connect to Cloud SQL"
}

show_connection_info() {
  local sql_ip="$1"

  log "Cloud SQL setup complete"
  printf 'DB_HOST=%s\n' "${sql_ip}"
  printf 'DB_PORT=%s\n' "${db_port}"
  printf 'DB_NAME=%s\n' "${db_name}"
  printf 'DB_USER=%s\n' "${db_user}"
  printf 'DB_PASSWORD=<stored in GitLab variables or .env>\n'
}

main() {
  local vm_ip
  local sql_ip

  validate_arguments "$@"
  check_dependency "gcloud"
  check_dependency "grep"
  load_env

  vm_ip="$(get_vm_ip)" || fail "Could not read VM external IP"
  [[ -n "${vm_ip}" ]] || fail "VM external IP is empty"

  ensure_sql_instance "${vm_ip}"
  ensure_database
  ensure_user

  sql_ip="$(get_sql_ip)" || fail "Could not read Cloud SQL IP"
  [[ -n "${sql_ip}" ]] || fail "Cloud SQL IP is empty"

  install_postgresql_client_on_vm
  create_pgpass_on_vm "${sql_ip}"
  test_connection_from_vm "${sql_ip}"
  show_connection_info "${sql_ip}"
}

main "$@"
