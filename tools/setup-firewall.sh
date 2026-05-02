#!/bin/bash
#--------------------------------------------------------------
# Name:        setup-firewall.sh
# Description: Creates firewall rules for SSH, HTTP and HTTPS.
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

firewall_rule_exists() {
  gcloud compute firewall-rules describe "$1" >/dev/null 2>&1
}

create_rule_if_missing() {
  local rule_name="$1"
  local port="$2"
  local description="$3"

  if firewall_rule_exists "${rule_name}"; then
    echo "Firewall rule ${rule_name} already exists. Skipping."
  else
    echo "Creating firewall rule ${rule_name} for TCP ${port}"

    gcloud compute firewall-rules create "${rule_name}" \
      --project="${project_id}" \
      --allow="tcp:${port}" \
      --target-tags="${network_tag}" \
      --source-ranges="0.0.0.0/0" \
      --description="${description}"
  fi
}

main() {
  check_dependency gcloud

  create_rule_if_missing "allow-http-${network_tag}" "80" "Allow HTTP traffic"
  create_rule_if_missing "allow-https-${network_tag}" "443" "Allow HTTPS traffic"
  create_rule_if_missing "allow-ssh-${network_tag}" "22" "Allow SSH traffic"
}

main "$@"