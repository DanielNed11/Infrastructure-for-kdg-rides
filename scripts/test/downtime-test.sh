#!/usr/bin/env bash
set -euo pipefail

url="https://kdg-rides.duckdns.org/"

while true; do
  printf "%s " "$(date -u +%H:%M:%S)"
  curl -sS -o /dev/null -w "HTTP=%{http_code} TIME=%{time_total}\n" \
    --max-time 5 "${url}" || echo "FAILED"
  sleep 1
done
