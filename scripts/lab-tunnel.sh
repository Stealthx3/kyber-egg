#!/bin/bash
# Lab only: forward the lab VM's Pelican panel to http://localhost:8081 on the workstation.
# Runs in the foreground until stopped (Ctrl-C). Usage: scripts/lab-tunnel.sh [role]
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck disable=SC1091
source "$ROOT/lab.env"
IP="$("$ROOT/scripts/lab.sh" ip "${1:-main}")"
echo "lab-tunnel: http://localhost:8081 -> ${IP}:80 (Ctrl-C to stop)"
exec ssh -N -i "${LAB_SSH_KEY%.pub}" -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o LogLevel=ERROR \
  -o ExitOnForwardFailure=yes -L 127.0.0.1:8081:127.0.0.1:80 "${LAB_USER}@${IP}"
