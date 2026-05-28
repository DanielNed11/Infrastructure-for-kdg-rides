#!/bin/bash
#--------------------------------------------------------------
# Name:        destroy-infra.sh
# Description: Deletes Integration 4 Google Cloud resources.
# Author:      Paweł Ryfiak
# Version:     1.0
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

confirm_destroy() {
  if [ "${1:-}" = "--yes" ] || [ "${1:-}" = "-y" ]; then
    echo "Destroy confirmation skipped because ${1} was provided."
    return 0
  fi

  echo "This will delete:"
  echo "- VM: ${vm_name}"
  echo "- Firewall rules for tag: ${network_tag}"
  echo "- Cloud SQL instance: ${db_instance_name}"
  echo
  echo "Project: ${project_id}"
  echo

  printf "Type DESTROY to continue: "
  read -r confirmation

  # Remove possible Windows carriage return
  confirmation="${confirmation//$'\r'/}"

  echo "Confirmation received: ${confirmation}"

  if [ "${confirmation}" != "DESTROY" ]; then
    echo "Cancelled."
    exit 0
  fi
}

delete_vm() {
  echo "Deleting VM: ${vm_name}"

  gcloud compute instances delete "${vm_name}" \
    --project="${project_id}" \
    --zone="${zone}" \
    --quiet || true
}

delete_firewall_rule() {
  local rule_name="$1"

  echo "Deleting firewall rule: ${rule_name}"

  gcloud compute firewall-rules delete "${rule_name}" \
    --project="${project_id}" \
    --quiet || true
}

delete_cloud_sql() {
  echo "Deleting Cloud SQL instance: ${db_instance_name}"

  gcloud sql instances delete "${db_instance_name}" \
    --project="${project_id}" \
    --quiet || true
}

main() {
  check_dependency gcloud
  confirm_destroy "${1:-}"

  echo
  echo "[$(date '+%F %T')] Starting infrastructure destroy..."

  echo
  echo "[$(date '+%F %T')] Step 1/5: deleting VM..."
  delete_vm
  echo "[$(date '+%F %T')] VM delete command finished."

  echo
  echo "[$(date '+%F %T')] Step 2/5: deleting HTTP firewall rule..."
  delete_firewall_rule "allow-http-${network_tag}"

  echo
  echo "[$(date '+%F %T')] Step 3/5: deleting HTTPS firewall rule..."
  delete_firewall_rule "allow-https-${network_tag}"

  echo
  echo "[$(date '+%F %T')] Step 4/5: deleting SSH firewall rule..."
  delete_firewall_rule "allow-ssh-${network_tag}"

  echo
  echo "[$(date '+%F %T')] Step 5/5: deleting Cloud SQL instance..."
  echo "Cloud SQL deletion can take several minutes. Wait until this finishes."
  delete_cloud_sql
  echo "[$(date '+%F %T')] Cloud SQL delete command finished."

  echo
  echo "[$(date '+%F %T')] Destroy complete."
}

main "$@"