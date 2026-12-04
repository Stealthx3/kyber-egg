#!/bin/bash
# Lab only: configure the Pelican panel and Wings that scripts/provision.sh installed, import
# egg-kyber.json from the synced working tree and create the test server "KYBER lab".
# Idempotent; re-running re-imports the egg (same UUID, so it updates in place). Run with:
#   scripts/lab.sh run 'bash scripts/lab-pelican.sh'
# The panel admin login is written to ~/pelican-admin.txt (lab-only random password).
set -euo pipefail

PORT="${KYBER_LAB_PORT:-27015}"   # deliberately not 25200, to exercise the port relay
IP="$(ip -4 route get 1 | awk '{for (i = 1; i < NF; i++) if ($i == "src") {print $(i + 1); exit}}')"
C=pelican-panel-1
art() { sudo docker exec -i "$C" php artisan "$@"; }
envset() { # envset KEY VALUE: set or replace KEY in the panel's .env
  sudo docker exec -i "$C" sh -c 'f=/pelican-data/.env; grep -v "^$1=" "$f" > "$f.new"; echo "$1=$2" >> "$f.new"; cat "$f.new" > "$f"; rm "$f.new"' sh "$1" "$2"
}

for _ in $(seq 1 60); do sudo docker exec "$C" test -f /pelican-data/.env && break; sleep 2; done

if ! sudo docker exec "$C" grep -q '^APP_INSTALLED=true' /pelican-data/.env; then
  echo "== panel: database and first setup"
  envset APP_URL "http://localhost:8081"
  envset DB_CONNECTION sqlite
  envset DB_DATABASE /pelican-data/database/database.sqlite
  sudo docker exec "$C" touch /pelican-data/database/database.sqlite
  art migrate --force --seed --no-interaction | tail -n 2
  envset APP_INSTALLED true
  sudo docker restart "$C" >/dev/null
  for _ in $(seq 1 60); do curl -fs -o /dev/null "http://127.0.0.1/login" && break; sleep 2; done
fi

if [[ ! -s ~/pelican-admin.txt ]]; then
  echo "== panel: admin user"
  pw="$(head -c 18 /dev/urandom | base64 | tr -d '/+=')"
  art p:user:make --email=admin@example.com --username=labadmin --password="$pw" --admin=1 --no-interaction >/dev/null
  umask 077
  printf 'Pelican lab panel: http://localhost:8081 (run scripts/lab-tunnel.sh on the workstation)\nUsername: labadmin\nEmail: admin@example.com\nPassword: %s\n' "$pw" > ~/pelican-admin.txt
fi

if ! art p:node:list 2>/dev/null | grep -q kyber-lab; then
  echo "== panel: node kyber-lab (${IP})"
  art p:node:make --no-interaction --name=kyber-lab --description=lab --fqdn="$IP" --public=1 --scheme=http \
    --proxy=0 --maintenance=0 --maxMemory=0 --overallocateMemory=-1 --maxDisk=0 --overallocateDisk=-1 \
    --maxCpu=0 --overallocateCpu=-1 --uploadSize=256 --daemonListeningPort=8080 --daemonConnectingPort=8080 \
    --daemonSFTPPort=2022 --daemonSFTPAlias= --daemonBase=/var/lib/pelican/volumes
fi

echo "== Wings: config and start"
# Wings reaches the panel at the guest's own address; the browser's console websocket comes
# from the tunnelled localhost:8081, so allow that origin.
art p:node:configuration 1 --format=yaml | sed "s#^remote: .*#remote: http://${IP}#" | sudo tee /etc/pelican/config.yml >/dev/null
sudo grep -q '^allowed_origins:' /etc/pelican/config.yml \
  && sudo sed -i 's#^allowed_origins:.*#allowed_origins: ["http://localhost:8081"]#' /etc/pelican/config.yml \
  || echo 'allowed_origins: ["http://localhost:8081"]' | sudo tee -a /etc/pelican/config.yml >/dev/null
sudo systemctl enable --now wings >/dev/null
sudo systemctl restart wings
sleep 3
systemctl is-active wings

echo "== egg, allocation and server"
sudo docker exec -i "$C" php /kyber-egg/scripts/lab-pelican.php "$IP" "$PORT"
echo "lab-pelican: panel http://localhost:8081 through scripts/lab-tunnel.sh (login in ~/pelican-admin.txt)"
