#!/bin/bash
# Standard Pelican entrypoint: resolve the egg's STARTUP command and run it.
cd /home/container || exit 1

# Make the internal Docker IP address available to processes.
INTERNAL_IP=$(ip route get 1 2>/dev/null | awk '{print $(NF-2); exit}')
export INTERNAL_IP

echo "Running on Debian $(cat /etc/debian_version)"

# Replace {{VAR}} placeholders with ${VAR} and expand them.
# shellcheck disable=SC2016
MODIFIED_STARTUP=$(eval echo "$(echo "${STARTUP}" | sed -e 's/{{/${/g' -e 's/}}/}/g')")
echo ":/home/container$ ${MODIFIED_STARTUP}"

# exec: the startup command (kyber-server) replaces this shell, so the panel's stop signal
# reaches it directly and it can shut the game down in order.
eval "exec ${MODIFIED_STARTUP}"
