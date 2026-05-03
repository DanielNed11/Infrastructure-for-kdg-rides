#!/bin/bash
#--------------------------------------------------------------
# Name:        setup-cloud-sql.sh
# Description: Creates Cloud SQL PostgreSQL, allows only VM IP,
#              installs PostgreSQL client on VM and tests connection.
# Author:      Paweł Ryfiak
# Version:     1.1
# Requires:    gcloud
#--------------------------------------------------------------

set -e

script_dir="$(cd "$(dirname "$0")" && pwd)"
source "${script_dir}/config.env"

error_exit() {
  echo "Error in $(basename "$0"): $1" >&2
  exit 1
}

check_dependency() {
  command -v "$1" >/dev/null || error_exit "$1 is not installed"
}

get_vm_ip() {
  gcloud compute instances describe "${vm_name}" \
    --zone="${zone}" \
    --format="value(networkInterfaces[0].accessConfigs[0].natIP)"
}

get_sql_ip() {
  gcloud sql instances describe "${db_instance_name}" \
    --project="${project_id}" \
    --format="value(ipAddresses[0].ipAddress)"
}

sql_instance_exists() {
  gcloud sql instances describe "${db_instance_name}" \
    --project="${project_id}" >/dev/null 2>&1
}

database_exists() {
  gcloud sql databases list \
    --project="${project_id}" \
    --instance="${db_instance_name}" \
    --format="value(name)" | grep -Fxq "${db_name}"
}

user_exists() {
  gcloud sql users list \
    --project="${project_id}" \
    --instance="${db_instance_name}" \
    --format="value(name)" | grep -Fxq "${db_user}"
}

create_sql_instance() {
  local vm_ip="$1"

  echo "Creating Cloud SQL instance: ${db_instance_name}"
  echo "This can take several minutes for ${db_version}. Do not stop the script."

  gcloud sql instances create "${db_instance_name}" \
    --project="${project_id}" \
    --database-version="${db_version}" \
    --tier="${db_tier}" \
    --region="${region}" \
    --edition="ENTERPRISE" \
    --storage-size="10GB" \
    --authorized-networks="${vm_ip}/32"
}

patch_authorized_networks() {
  local vm_ip="$1"

  echo "Restricting Cloud SQL access to VM IP: ${vm_ip}/32"

  gcloud sql instances patch "${db_instance_name}" \
    --project="${project_id}" \
    --authorized-networks="${vm_ip}/32" \
    --quiet
}

create_database() {
  if database_exists; then
    echo "Database ${db_name} already exists. Skipping."
  else
    echo "Creating database: ${db_name}"

    gcloud sql databases create "${db_name}" \
      --project="${project_id}" \
      --instance="${db_instance_name}"
  fi
}

create_user() {
  if user_exists; then
    echo "Database user ${db_user} already exists. Updating password."

    gcloud sql users set-password "${db_user}" \
      --project="${project_id}" \
      --instance="${db_instance_name}" \
      --password="${db_password}"
  else
    echo "Creating database user: ${db_user}"

    gcloud sql users create "${db_user}" \
      --project="${project_id}" \
      --instance="${db_instance_name}" \
      --password="${db_password}"
  fi
}

install_postgresql_client_on_vm() {
  echo "Installing PostgreSQL client on VM: ${vm_name}"

  gcloud compute ssh "${ssh_user}@${vm_name}" \
    --zone="${zone}" \
    --command="
set -e

sudo apt update
sudo apt install -y postgresql-client

psql --version
"
}

create_pgpass_on_vm() {
  local sql_ip="$1"

  echo "Creating .pgpass file on VM for PostgreSQL connection"

  gcloud compute ssh "${ssh_user}@${vm_name}" \
    --zone="${zone}" \
    --command="
set -e

cat > ~/.pgpass <<EOF
${sql_ip}:5432:${db_name}:${db_user}:${db_password}
EOF

chmod 600 ~/.pgpass
"
}

test_connection_from_vm() {
  local sql_ip="$1"

  echo "Testing PostgreSQL connection from VM to Cloud SQL"

  gcloud compute ssh "${ssh_user}@${vm_name}" \
    --zone="${zone}" \
    --command="
set -e

psql \
  --host='${sql_ip}' \
  --port='5432' \
  --username='${db_user}' \
  --dbname='${db_name}' \
  --command='SELECT current_database(), current_user;'
"
}

show_connection_info() {
  local sql_ip="$1"

  echo
  echo "Cloud SQL setup complete."
  echo
  echo "Give these values to the backend/deployment person:"
  echo "DB_HOST=${sql_ip}"
  echo "DB_PORT=5432"
  echo "DB_NAME=${db_name}"
  echo "DB_USER=${db_user}"
  echo "DB_PASSWORD=<stored in GitLab variables, not committed>"
  echo
}

main() {
  check_dependency gcloud

  vm_ip=$(get_vm_ip)

  if [ -z "${vm_ip}" ]; then
    error_exit "Could not read VM external IP"
  fi

  if sql_instance_exists; then
    echo "Cloud SQL instance already exists. Skipping creation."
    patch_authorized_networks "${vm_ip}"
  else
    create_sql_instance "${vm_ip}"
  fi

  create_database
  create_user

  sql_ip=$(get_sql_ip)

  if [ -z "${sql_ip}" ]; then
    error_exit "Could not read Cloud SQL public IP"
  fi

  install_postgresql_client_on_vm
  create_pgpass_on_vm "${sql_ip}"
  test_connection_from_vm "${sql_ip}"
  show_connection_info "${sql_ip}"
}

main "$@"