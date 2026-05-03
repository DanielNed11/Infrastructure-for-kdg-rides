#!/bin/bash
#--------------------------------------------------------------
# Name:        setup-nginx.sh
# Description: Configures Nginx as reverse proxy to the app port.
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

configure_nginx() {
  echo "Configuring Nginx reverse proxy on ${vm_name}"

  gcloud compute ssh "${ssh_user}@${vm_name}" \
    --zone="${zone}" \
    --command="
set -e

echo 'Installing/checking Nginx dependencies...'
sudo apt update
sudo apt install -y nginx curl ca-certificates

echo 'Creating Nginx configuration directories if missing...'
sudo mkdir -p /etc/nginx/sites-available
sudo mkdir -p /etc/nginx/sites-enabled

echo 'Enabling and starting Nginx...'
sudo systemctl enable nginx
sudo systemctl start nginx

echo 'Writing Nginx reverse proxy configuration...'
sudo tee /etc/nginx/sites-available/integration4 > /dev/null <<'EOF'
server {
    listen 80;
    server_name ${full_domain};

    location / {
        proxy_pass http://127.0.0.1:${app_port};
        proxy_http_version 1.1;

        proxy_set_header Host \$host;
        proxy_set_header X-Real-IP \$remote_addr;
        proxy_set_header X-Forwarded-For \$proxy_add_x_forwarded_for;
        proxy_set_header X-Forwarded-Proto \$scheme;
    }
}
EOF

echo 'Enabling Integration 4 Nginx site...'
sudo ln -sf /etc/nginx/sites-available/integration4 /etc/nginx/sites-enabled/integration4
sudo rm -f /etc/nginx/sites-enabled/default

echo 'Testing Nginx configuration...'
sudo nginx -t

echo 'Reloading Nginx...'
sudo systemctl reload nginx

echo 'Nginx status:'
sudo systemctl status nginx --no-pager
"
}

main() {
  check_dependency gcloud
  configure_nginx
}

main "$@"