#!/bin/bash
#--------------------------------------------------------------
# Name:        create-vm.sh
# Description: Creates the Integration 4 GCE VM with Ubuntu 24.04.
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

vm_exists() {
  gcloud compute instances describe "${vm_name}" \
    --zone="${zone}" >/dev/null 2>&1
}

create_vm() {
  echo "Creating VM: ${vm_name}"

  gcloud compute instances create "${vm_name}" \
    --project="${project_id}" \
    --zone="${zone}" \
    --machine-type="${machine_type}" \
    --image-project="${image_project}" \
    --image-family="${image_family}" \
    --boot-disk-type="pd-balanced" \
    --boot-disk-size="${boot_disk_size}" \
    --tags="${network_tag}" \
    --metadata startup-script='#!/bin/bash
apt update
apt install -y nginx curl ca-certificates
systemctl enable nginx
systemctl start nginx
'
}

show_vm_ip() {
  echo "External IP:"
  gcloud compute instances describe "${vm_name}" \
    --zone="${zone}" \
    --format="value(networkInterfaces[0].accessConfigs[0].natIP)"
}

main() {
  check_dependency gcloud

  if vm_exists; then
    echo "VM ${vm_name} already exists. Skipping creation."
  else
    create_vm
  fi

  show_vm_ip
}

main "$@"