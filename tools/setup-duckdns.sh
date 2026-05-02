#!/bin/bash
#--------------------------------------------------------------
# Name:        setup-duckdns.sh
# Description: Updates DuckDNS record to point to the VM public IP.
# Author:      Paweł Ryfiak
# Version:     1.0
# Requires:    gcloud, curl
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

update_duckdns() {
  local vm_ip="$1"

  echo "Updating DuckDNS:"
  echo "${full_domain} -> ${vm_ip}"

  response=$(curl -s "https://www.duckdns.org/update?domains=${duckdns_domain}&token=${duckdns_token}&ip=${vm_ip}")

  if [ "${response}" != "OK" ]; then
    error_exit "DuckDNS update failed. Response: ${response}"
  fi

  echo "DuckDNS updated successfully."
}

main() {
  check_dependency gcloud
  check_dependency curl

  vm_ip=$(get_vm_ip)

  if [ -z "${vm_ip}" ]; then
    error_exit "Could not read VM external IP"
  fi

  update_duckdns "${vm_ip}"
}

main "$@"