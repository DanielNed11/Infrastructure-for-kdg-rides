#!/usr/bin/env bash

set -euo pipefail

script_name="$(basename "$0")"

script_dir="$(cd "$(dirname "$0")" && pwd)"
repo_dir="$(cd "${script_dir}/.." && pwd)"

project_id=""
vm_name=""
zone=""
domain=""
letsencrypt_email=""
nginx_config="/etc/nginx/conf.d/kdgrides.conf"
nginx_upstream_config="/etc/nginx/conf.d/kdgrides-upstream.conf"

usage() {
  cat <<EOF
Usage: ${script_name} [--help]

Install and configure Nginx on the Integration 4 VM.

The script configures:
  - reverse proxy domain from full_domain in .env
  - load-balanced app ports: 127.0.0.1:8081 and 127.0.0.1:8082
  - HTTPS certificate with Certbot and Let's Encrypt

Required environment variables:
  letsencrypt_email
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

  project_id="${project_id:-team-15-integration-4}"
  vm_name="${vm_name:-integration4-app-vm}"
  zone="${zone:-europe-west1-b}"
  domain="${full_domain:-kdg-rides.duckdns.org}"
  letsencrypt_email="${letsencrypt_email:-}"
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

run_remote() {
  local remote_command="$1"

  gcloud compute ssh "${ssh_user}@${vm_name}" \
    --zone="${zone}" \
    --project="${project_id}" \
    --command="${remote_command}"
}

install_nginx_and_certbot() {
  run_remote "
    set -e
    sudo dnf -y install https://dl.fedoraproject.org/pub/epel/epel-release-latest-9.noarch.rpm
    sudo dnf -y install nginx certbot python3-certbot-nginx
  " || fail "Could not install Nginx and Certbot"

  log "Installed Nginx and Certbot"
}

write_nginx_config() {
  run_remote "
    set -e
    sudo tee ${nginx_upstream_config} >/dev/null <<'NGINX_UPSTREAM'
upstream kdgrides_app {
  ip_hash;
  server 127.0.0.1:8081 max_fails=3 fail_timeout=10s;
  server 127.0.0.1:8082 max_fails=3 fail_timeout=10s;
}
NGINX_UPSTREAM

    sudo tee ${nginx_config} >/dev/null <<'NGINX_CONFIG'
map \$http_upgrade \$connection_upgrade {
  default upgrade;
  '' close;
}

server {
  listen 80;
  server_name ${domain};
  client_max_body_size 10m;

  location /ws/ {
      proxy_pass http://kdgrides_app;
      proxy_http_version 1.1;
      proxy_set_header Upgrade \$http_upgrade;
      proxy_set_header Connection \$connection_upgrade;
      proxy_set_header Host \$host;
      proxy_set_header X-Real-IP \$remote_addr;
      proxy_set_header X-Forwarded-For \$proxy_add_x_forwarded_for;
      proxy_set_header X-Forwarded-Proto \$scheme;
      proxy_set_header X-Forwarded-Host \$host;
      proxy_set_header X-Forwarded-Port \$server_port;
      proxy_read_timeout 3600s;
      proxy_send_timeout 3600s;
      proxy_buffering off;
      proxy_cache off;
  }

  location / {
      proxy_pass http://kdgrides_app;
      proxy_http_version 1.1;
      proxy_set_header Host \$host;
      proxy_set_header X-Real-IP \$remote_addr;
      proxy_set_header X-Forwarded-For \$proxy_add_x_forwarded_for;
      proxy_set_header X-Forwarded-Proto \$scheme;
  }
}
NGINX_CONFIG
  sudo nginx -t
  sudo systemctl enable --now nginx
  sudo systemctl reload nginx
  " || fail "Could not apply Nginx config"

  log "Configured Nginx reverse proxy and load balancer"
}

enable_nginx_proxy_to_local_ports() {
  run_remote "
    if command -v getenforce >/dev/null 2>&1 && [[ \"\$(getenforce)\" == \"Enforcing\" ]]; then
      sudo setsebool -P httpd_can_network_connect 1
    fi
  " || fail "Could not configure SELinux for Nginx proxying"
}

obtain_certificate() {
  run_remote "
    set -e
    sudo certbot --nginx \
      --domain ${domain} \
      --email ${letsencrypt_email} \
      --agree-tos \
      --non-interactive \
      --redirect
    sudo nginx -t
    sudo systemctl reload nginx
  " || fail "Could not obtain Let's Encrypt certificate"

  log "Configured HTTPS certificate for ${domain}"
}

main() {
  validate_arguments "$@"
  check_dependency "gcloud"
  load_env
  install_nginx_and_certbot
  write_nginx_config
  enable_nginx_proxy_to_local_ports
  obtain_certificate
}

main "$@"
