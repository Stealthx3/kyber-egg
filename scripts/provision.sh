#!/bin/bash
# Lab guest provisioning (VM-LAB-STANDARD §6): Docker, Pelican Wings and a Pelican panel in Docker,
# so the egg is tested exactly as production runs it. Idempotent. Run with:
#   scripts/lab.sh run 'bash scripts/provision.sh'
set -euo pipefail

WINGS_VERSION="${WINGS_VERSION:-v1.0.0-rc.4}"
PANEL_IMAGE="${PANEL_IMAGE:-ghcr.io/pelican/panel:latest}"
IP="$(ip -4 route get 1 | awk '{for (i = 1; i < NF; i++) if ($i == "src") {print $(i + 1); exit}}')"

echo "== packages"
sudo apt-get update -qq
sudo DEBIAN_FRONTEND=noninteractive apt-get install -y -qq docker.io docker-cli docker-compose curl jq >/dev/null
sudo systemctl enable --now docker >/dev/null
sudo usermod -aG docker "$USER"

echo "== Wings ${WINGS_VERSION}"
if [[ "$(/usr/local/bin/wings --version 2>/dev/null || true)" != *"${WINGS_VERSION#v}"* ]]; then
  tmp="$(mktemp -d)"
  base="https://github.com/pelican-dev/wings/releases/download/${WINGS_VERSION}"
  curl -fsSL -o "$tmp/wings_linux_amd64" "$base/wings_linux_amd64"
  curl -fsSL -o "$tmp/checksums.txt" "$base/checksums.txt"
  (cd "$tmp" && grep ' wings_linux_amd64$' checksums.txt | sha256sum -c --quiet -)
  sudo install -m 0755 "$tmp/wings_linux_amd64" /usr/local/bin/wings
  rm -r "$tmp"
fi
sudo mkdir -p /etc/pelican /var/run/wings
sudo tee /etc/systemd/system/wings.service >/dev/null <<'UNIT'
[Unit]
Description=Wings Daemon
After=docker.service
Requires=docker.service
PartOf=docker.service

[Service]
User=root
WorkingDirectory=/etc/pelican
LimitNOFILE=4096
PIDFile=/var/run/wings/daemon.pid
ExecStart=/usr/local/bin/wings
Restart=on-failure
StartLimitInterval=180
StartLimitBurst=30
RestartSec=5s

[Install]
WantedBy=multi-user.target
UNIT
sudo systemctl daemon-reload

echo "== Pelican panel (${PANEL_IMAGE}): http://localhost:8081 via scripts/lab-tunnel.sh"
sudo mkdir -p /opt/pelican
sudo tee /opt/pelican/compose.yml >/dev/null <<YAML
services:
  panel:
    image: ${PANEL_IMAGE}
    restart: unless-stopped
    ports:
      - "80:80"
    extra_hosts:
      - "host.docker.internal:host-gateway"
    volumes:
      - pelican-data:/pelican-data
      - pelican-logs:/var/www/html/storage/logs
      - pelican-plugins:/var/www/html/plugins
      - /home/${USER}/src:/kyber-egg:ro
    environment:
      # Reached from the workstation through an SSH tunnel (scripts/lab-tunnel.sh) at localhost:8081;
      # BEHIND_PROXY makes Caddy answer on :80 for any host name.
      APP_URL: "http://localhost:8081"
      BEHIND_PROXY: "true"
      APP_DEBUG: "false"
      APP_ENV: "production"
      MAIL_DRIVER: "log"
      XDG_DATA_HOME: /pelican-data
# Wings creates its own network on Docker's second default range; the panel must not take that first.
networks:
  default:
    ipam:
      config:
        - subnet: 172.30.0.0/16
volumes:
  pelican-data:
  pelican-logs:
  pelican-plugins:
YAML
sudo docker compose version >/dev/null 2>&1 && DC=(sudo docker compose) || DC=(sudo docker-compose)
"${DC[@]}" -f /opt/pelican/compose.yml up -d --quiet-pull
echo "provision: done (panel on :80 in the guest, Wings installed, not configured yet)"
