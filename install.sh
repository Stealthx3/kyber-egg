#!/bin/bash
# KYBER (Star Wars Battlefront II) install script for Pelican.
# Runs inside the yolk image (it ships kyber_cli and the launcher) with entrypoint bash.
# The server's files are at /mnt/server. Source of truth for the egg: tools/build-egg.py embeds it.
set -uo pipefail

SERVER=/mnt/server
GAME_DIR="${SERVER}/${GAME_FOLDER:-battlefront}"
cd "$SERVER" || exit 1
mkdir -p "$GAME_DIR" "${SERVER}/${MOD_FOLDER:-mods}"

# 1. Game files -----------------------------------------------------------------
if [[ -f "${GAME_DIR}/starwarsbattlefrontii.exe" && "${FORCE_GAME_DOWNLOAD:-0}" != "1" ]]; then
  echo "Battlefront II is already in ${GAME_DIR}; skipping the download."
  echo "(Set 'Force Game Download' to 1 and reinstall to download it again.)"
elif [[ -z "${EA_TOKEN:-}" ]]; then
  echo "EA Token is empty, so the game was not downloaded. Either:"
  echo "  - run 'kyber_cli get_ea_token', paste the token into 'EA Token' and reinstall right away (it expires quickly), or"
  echo "  - upload a Battlefront II install (starwarsbattlefrontii.exe at its root) into '${GAME_FOLDER:-battlefront}' over SFTP."
else
  echo "Downloading STAR WARS Battlefront II (about 100 GB) into ${GAME_DIR}. This takes a while ..."
  if ! /opt/kyber/kyber_cli download_game -p "$GAME_DIR" -t "$EA_TOKEN"; then
    echo "kyber_cli download_game failed. EA tokens expire quickly: generate a fresh one and reinstall."
    exit 1
  fi
  if [[ ! -f "${GAME_DIR}/starwarsbattlefrontii.exe" ]]; then
    echo "The download finished but starwarsbattlefrontii.exe is not at the root of ${GAME_DIR}."
    exit 1
  fi
fi

# 2. Wine runtime: pre-fetch a non-bundled build so the first boot is fast ----------
if [[ "${WINE_VERSION:-bundled}" != "bundled" || "${WINE_RUNTIME:-proton-ge}" == proton || "${WINE_RUNTIME:-proton-ge}" == proton-cachyos ]]; then
  echo "Pre-fetching the Wine runtime (${WINE_RUNTIME:-proton-ge} ${WINE_VERSION:-latest}) ..."
  HOME="$SERVER" /usr/local/bin/kyber-server --resolve-only || echo "Pre-fetch failed; the server will retry on boot."
fi

# 3. Example map rotation (used only when the Map Rotation variable is empty) ------------
if [[ ! -f "${SERVER}/maprotation.txt" ]]; then
  cat > "${SERVER}/maprotation.txt" <<'ROT'
# One entry per line: Mode;MapPath   (lines starting with # are ignored)
# Leave every line commented out to use KYBER's default (Heroes vs Villains on Geonosis),
# or paste a rotation exported from the KYBER Launcher into the "Map Rotation" variable instead.
#HeroesVersusVillains;S5_1/Levels/MP/Geonosis_01/Geonosis_01
ROT
fi

# The installer runs as root; give everything it wrote to the owner Wings set on /mnt/server.
echo "Setting file ownership for the server user ..."
chown -R --reference="$SERVER" "$SERVER"

echo "KYBER install complete."
exit 0
