#!/bin/bash
#--------------------------------------------------------------
# Name:        setup-all.sh
# Description: Runs all Integration 4 infrastructure setup scripts
#              in the correct order.
# Author:      Paweł Ryfiak
# Version:     1.0
# Requires:    bash, gcloud, curl
#--------------------------------------------------------------

set -e

script_dir="$(cd "$(dirname "$0")" && pwd)"
source "${script_dir}/config.env"

total_steps=6
current_step=0

error_exit() {
  echo
  echo "Error in $(basename "$0"): $1" >&2
  echo "Infrastructure setup stopped." >&2
  exit 1
}

check_dependency() {
  command -v "$1" >/dev/null || error_exit "$1 is not installed"
}

validate_config() {
  [ -n "${project_id}" ] || error_exit "project_id is empty in config.env"
  [ -n "${region}" ] || error_exit "region is empty in config.env"
  [ -n "${zone}" ] || error_exit "zone is empty in config.env"
  [ -n "${vm_name}" ] || error_exit "vm_name is empty in config.env"
  [ -n "${network_tag}" ] || error_exit "network_tag is empty in config.env"
  [ -n "${ssh_user}" ] || error_exit "ssh_user is empty in config.env"
  [ -n "${duckdns_domain}" ] || error_exit "duckdns_domain is empty in config.env"
  [ -n "${duckdns_token}" ] || error_exit "duckdns_token is empty in config.env"
  [ -n "${full_domain}" ] || error_exit "full_domain is empty in config.env"
  [ -n "${app_port}" ] || error_exit "app_port is empty in config.env"
  [ -n "${letsencrypt_email}" ] || error_exit "letsencrypt_email is empty in config.env"
  [ -n "${db_instance_name}" ] || error_exit "db_instance_name is empty in config.env"
  [ -n "${db_name}" ] || error_exit "db_name is empty in config.env"
  [ -n "${db_user}" ] || error_exit "db_user is empty in config.env"
  [ -n "${db_password}" ] || error_exit "db_password is empty in config.env"

  if [[ "${duckdns_domain}" == *".duckdns.org"* ]]; then
    error_exit "duckdns_domain should be only the subdomain, for example: kdg-rides"
  fi

  if [ "${letsencrypt_email}" = "your-email@example.com" ]; then
    error_exit "Change letsencrypt_email in config.env"
  fi
}

run_step() {
  local description="$1"
  local script_name="$2"

  current_step=$((current_step + 1))

  echo
  echo "============================================================"
  echo "Step ${current_step}/${total_steps}: ${description}"
  echo "Script: ${script_name}"
  echo "============================================================"

  if [ ! -x "${script_dir}/${script_name}" ]; then
    error_exit "${script_name} is missing or not executable. Run: chmod +x ${script_name}"
  fi

  "${script_dir}/${script_name}" || error_exit "${script_name} failed"

  echo
  echo "Step ${current_step}/${total_steps} completed: ${description}"
}

wait_for_dns() {
  echo
  echo "Checking DNS propagation for ${full_domain}"

  local expected_ip
  expected_ip=$(gcloud compute instances describe "${vm_name}" \
    --zone="${zone}" \
    --format="value(networkInterfaces[0].accessConfigs[0].natIP)")

  if [ -z "${expected_ip}" ]; then
    error_exit "Could not read VM external IP"
  fi

  echo "Expected IP: ${expected_ip}"

  for attempt in $(seq 1 20); do
    resolved_ip=$(nslookup "${full_domain}" 8.8.8.8 2>/dev/null | awk '/^Address: / { print $2 }' | tail -n 1)

    echo "DNS check ${attempt}/20: ${resolved_ip:-not-resolved-yet}"

    if [ "${resolved_ip}" = "${expected_ip}" ]; then
      echo "DNS points to the correct VM IP."
      return 0
    fi

    sleep 10
  done

  error_exit "DNS did not update to ${expected_ip}. Check DuckDNS token/domain or DNS cache."
}

wait_for_http() {
  echo
  echo "Checking HTTP access for ${full_domain}"

  for attempt in $(seq 1 20); do
    http_status=$(curl -s -o /dev/null -w "%{http_code}" "http://${full_domain}" || true)

    echo "HTTP check ${attempt}/20: status ${http_status}"

    if [ "${http_status}" = "200" ] || [ "${http_status}" = "301" ] || [ "${http_status}" = "302" ] || [ "${http_status}" = "502" ]; then
      echo "HTTP is reachable. Status ${http_status} is acceptable before backend deployment."
      return 0
    fi

    sleep 10
  done

  error_exit "HTTP is not reachable. Check firewall rules, VM tag, Nginx, and DuckDNS."
}

show_summary() {
  local vm_ip
  local sql_ip

  vm_ip=$(gcloud compute instances describe "${vm_name}" \
    --zone="${zone}" \
    --format="value(networkInterfaces[0].accessConfigs[0].natIP)" 2>/dev/null || true)

  sql_ip=$(gcloud sql instances describe "${db_instance_name}" \
    --project="${project_id}" \
    --format="value(ipAddresses[0].ipAddress)" 2>/dev/null || true)

  echo
  echo "============================================================"
  echo "Infrastructure setup finished"
  echo "============================================================"
  echo "Project:       ${project_id}"
  echo "VM:            ${vm_name}"
  echo "VM IP:         ${vm_ip}"
  echo "Domain:        https://${full_domain}"
  echo "App upstream:  http://127.0.0.1:${app_port}"
  echo "Cloud SQL:     ${db_instance_name}"
  echo "SQL IP:        ${sql_ip}"
  echo
  echo "Give to backend/deployment person:"
  echo "DB_HOST=${sql_ip}"
  echo "DB_PORT=5432"
  echo "DB_NAME=${db_name}"
  echo "DB_USER=${db_user}"
  echo "DB_PASSWORD=<store in GitLab variables>"
  echo
}

main() {
  check_dependency gcloud
  check_dependency curl
  check_dependency nslookup

  validate_config

  echo "Starting full Integration 4 infrastructure setup"
  echo "Project: ${project_id}"
  echo "Domain:  ${full_domain}"
  echo

  run_step "Create GCE VM" "create-vm.sh"
  run_step "Create firewall rules" "setup-firewall.sh"
  run_step "Update DuckDNS" "setup-duckdns.sh"

  wait_for_dns

  run_step "Configure Nginx reverse proxy" "setup-nginx.sh"

  wait_for_http

  run_step "Configure HTTPS with Certbot" "setup-certbot.sh"
  run_step "Create Cloud SQL and test database connection" "setup-cloud-sql.sh"

  show_summary
}

main "$@"