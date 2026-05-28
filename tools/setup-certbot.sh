#!/bin/bash
#--------------------------------------------------------------
# Name:        setup-certbot.sh
# Description: Installs Certbot and enables HTTPS with Let's Encrypt.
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

validate_config() {
  [ -n "${full_domain}" ] || error_exit "full_domain is empty in config.env"
  [ -n "${letsencrypt_email}" ] || error_exit "letsencrypt_email is empty in config.env"
  [ -n "${ssh_user}" ] || error_exit "ssh_user is empty in config.env"
  [ -n "${vm_name}" ] || error_exit "vm_name is empty in config.env"
  [ -n "${zone}" ] || error_exit "zone is empty in config.env"

  if [ "${letsencrypt_email}" = "your-email@example.com" ]; then
    error_exit "Change letsencrypt_email in config.env before running this script"
  fi
}

setup_https() {
  echo "Installing Certbot and enabling HTTPS for ${full_domain}"
  echo "Let's Encrypt email: ${letsencrypt_email}"

  gcloud compute ssh "${ssh_user}@${vm_name}" \
    --zone="${zone}" \
    --command="
set -e

echo 'Installing Certbot...'
sudo apt-get update
sudo apt-get install -y certbot python3-certbot-nginx

echo 'Checking Nginx configuration before Certbot...'
sudo nginx -t

echo 'Checking if Nginx has matching server_name...'
if ! sudo nginx -T 2>/dev/null | grep -q \"server_name ${full_domain}\"; then
  echo 'Nginx does not contain server_name ${full_domain}' >&2
  echo 'Run setup-nginx.sh before setup-certbot.sh.' >&2
  exit 1
fi

echo 'Requesting/installing certificate...'
sudo certbot --nginx \
  -d '${full_domain}' \
  --non-interactive \
  --agree-tos \
  --redirect \
  -m '${letsencrypt_email}'

echo 'Reloading Nginx...'
sudo systemctl reload nginx

echo 'Testing certificate renewal...'
sudo certbot renew --dry-run
"
}

main() {
  check_dependency gcloud
  validate_config
  setup_https
}

main "$@"