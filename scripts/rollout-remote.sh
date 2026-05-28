#!/usr/bin/env bash

set -euo pipefail

script_name="$(basename "$0")"

usage() {
  cat <<EOF
Usage: ${script_name} IMAGE REGISTRY_SERVER REGISTRY_USER CONTAINER_PORT CONTAINER_A PORT_A CONTAINER_B PORT_B HEALTH_PATH

Run the VM-side rolling deployment.

This script is normally copied to the VM and called by scripts/deploy.sh.
EOF
}

fail() {
  printf '[remote-deploy] ERROR: %s\n' "$*" >&2
  exit 1
}

validate_arguments() {
  if [[ "$#" -eq 1 && "$1" == "--help" ]]; then
    usage
    exit 0
  fi

  if [[ "$#" -ne 9 ]]; then
    usage >&2
    fail "Expected 9 arguments, got $#"
  fi
}

validate_arguments "$@"

image="$1"
registry_server="$2"
registry_user="$3"
container_port="$4"
container_a="$5"
port_a="$6"
container_b="$7"
port_b="$8"
health_path="$9"

app_dir="/opt/kdgrides"
app_env_file="${app_dir}/app.env"
incoming_env_file="/tmp/kdgrides-app.env"
registry_password_file="/tmp/kdgrides-registry-password"
upstream_file="/etc/nginx/conf.d/kdgrides-upstream.conf"

log() {
  printf '[remote-deploy] %s\n' "$*"
}

require_command() {
  command -v "$1" >/dev/null 2>&1 \
    || fail "Required command '$1' is not installed on the VM"
}

is_app_healthy() {
  local port="$1"

  curl -fsS --max-time 3 "http://127.0.0.1:${port}${health_path}" >/dev/null 2>&1
}

wait_for_app() {
  local port="$1"

  for attempt in $(seq 1 30); do
    if is_app_healthy "${port}"; then
      return 0
    fi
    sleep 2
  done

  return 1
}

healthy_ports_except() {
  local excluded_port="$1"

  if [[ "${port_a}" != "${excluded_port}" ]] && is_app_healthy "${port_a}"; then
    printf '%s\n' "${port_a}"
  fi

  if [[ "${port_b}" != "${excluded_port}" ]] && is_app_healthy "${port_b}"; then
    printf '%s\n' "${port_b}"
  fi
}

healthy_ports_all() {
  if is_app_healthy "${port_a}"; then
    printf '%s\n' "${port_a}"
  fi

  if is_app_healthy "${port_b}"; then
    printf '%s\n' "${port_b}"
  fi
}

reload_nginx_with_ports() {
  local ports=("$@")
  local tmp_file
  local backup_file
  local port

  if [[ "${#ports[@]}" -eq 0 ]]; then
    fail "Cannot reload Nginx without at least one healthy backend port"
  fi

  tmp_file="$(mktemp)"
  backup_file="$(mktemp)"

  if [[ -f "${upstream_file}" ]]; then
    cp "${upstream_file}" "${backup_file}"
  fi

  {
    printf 'upstream kdgrides_app {\n'
    printf '  ip_hash;\n'
    for port in "${ports[@]}"; do
      printf '  server 127.0.0.1:%s max_fails=3 fail_timeout=10s;\n' "${port}"
    done
    printf '}\n'
  } >"${tmp_file}"

  cp "${tmp_file}" "${upstream_file}"

  if nginx -t >/dev/null 2>&1; then
    systemctl reload nginx
    rm -f "${tmp_file}" "${backup_file}"
    log "Nginx upstream now uses ports: ${ports[*]}"
    return 0
  fi

  if [[ -s "${backup_file}" ]]; then
    cp "${backup_file}" "${upstream_file}"
  else
    rm -f "${upstream_file}"
  fi

  rm -f "${tmp_file}" "${backup_file}"
  fail "Nginx configuration test failed; previous config was restored"
}

ensure_nginx_layout() {
  local nginx_site="/etc/nginx/conf.d/kdgrides.conf"

  if grep -qE '^[[:space:]]*upstream[[:space:]]+kdgrides_app' "${nginx_site}" 2>/dev/null; then
    fail "Nginx still has an inline kdgrides_app upstream. Run scripts/setup-nginx.sh once before deploy."
  fi
}

replace_container() {
  local container_name="$1"
  local host_port="$2"
  local other_ports=()
  local active_ports=()

  mapfile -t other_ports < <(healthy_ports_except "${host_port}")

  if [[ "${#other_ports[@]}" -gt 0 ]]; then
    log "Temporarily removing ${container_name} from Nginx"
    reload_nginx_with_ports "${other_ports[@]}"
  else
    log "No other healthy backend exists; this looks like an initial deployment"
  fi

  docker rm -f "${container_name}" >/dev/null 2>&1 || true

  docker run -d \
    --name "${container_name}" \
    --restart unless-stopped \
    --env-file "${app_env_file}" \
    -p "127.0.0.1:${host_port}:${container_port}" \
    "${image}" \
    >/dev/null

  if ! wait_for_app "${host_port}"; then
    docker logs --tail 200 "${container_name}" >&2 || true
    docker rm -f "${container_name}" >/dev/null 2>&1 || true

    if [[ "${#other_ports[@]}" -gt 0 ]]; then
      reload_nginx_with_ports "${other_ports[@]}"
    fi

    fail "${container_name} did not become healthy on port ${host_port}"
  fi

  mapfile -t active_ports < <(healthy_ports_all)
  reload_nginx_with_ports "${active_ports[@]}"
  log "Deployed ${container_name} on 127.0.0.1:${host_port}"
}

main() {
  require_command docker
  require_command curl
  require_command grep
  require_command nginx
  require_command systemctl
  ensure_nginx_layout

  mkdir -p "${app_dir}"
  mv "${incoming_env_file}" "${app_env_file}"
  chown root:root "${app_env_file}"
  chmod 600 "${app_env_file}"

  cat "${registry_password_file}" \
    | docker login "${registry_server}" \
      --username "${registry_user}" \
      --password-stdin \
      >/dev/null

  rm -f "${registry_password_file}"

  docker pull "${image}"

  if is_app_healthy "${port_a}" && ! is_app_healthy "${port_b}"; then
    replace_container "${container_b}" "${port_b}"
    replace_container "${container_a}" "${port_a}"
  else
    replace_container "${container_a}" "${port_a}"
    replace_container "${container_b}" "${port_b}"
  fi

  docker image prune -f --filter "until=168h" >/dev/null 2>&1 || true
  rm -f /tmp/kdgrides-rollout.sh
  log "Rolling deployment complete"
}

main "$@"
