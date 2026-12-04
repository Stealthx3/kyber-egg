#!/bin/bash
# KYBER (Star Wars Battlefront II) install script for Pelican.
# Runs inside the yolk image (it ships kyber_cli and the launcher) with entrypoint bash.
# The server's files are at /mnt/server. Source of truth for the egg: tools/build-egg.py embeds it.
set -uo pipefail

SERVER=/mnt/server
PROGRESS_INTERVAL=5   # seconds between download progress lines

# The running server sees these files at /home/container, and Maxima writes absolute
# paths into its Wine prefix (HOME is /home/container in the image). Point
# /home/container at the server folder so the installer uses the same paths.
if [[ ! -L /home/container ]]; then
  if [[ -e /home/container ]]; then mv /home/container /home/container.image || exit 1; fi
  ln -s "$SERVER" /home/container || exit 1
fi
export HOME=/home/container
GAME_DIR="${HOME}/${GAME_FOLDER:-battlefront}"
cd "$HOME" || exit 1
mkdir -p "$GAME_DIR" "${SERVER}/${MOD_FOLDER:-mods}"

# Wine refuses a prefix that another user owns ("... is not owned by you"), and an earlier
# install handed everything to the server user. Take Maxima's folder (with the prefix) back
# for this run; the chown at the end hands it over again.
MAXIMA_DIR="${XDG_DATA_HOME:-${HOME}/.local/share}/maxima"
if [[ -d "$MAXIMA_DIR" ]]; then chown -R "$(id -u):$(id -g)" "$MAXIMA_DIR" || exit 1; fi

# The game's installer steps open windows, and the install container has no display
# ("no driver could be loaded"), so Wine gets a virtual one (Xvfb ships in the image).
export XDG_RUNTIME_DIR="${XDG_RUNTIME_DIR:-$(mktemp -d /tmp/runtime.XXXXXX)}"
XVFB_PID=""
start_display() {
  local n=99
  [[ -n "${DISPLAY:-}" ]] && return 0
  if ! command -v Xvfb >/dev/null 2>&1; then echo "Xvfb is missing, so Wine has no display."; return 0; fi
  while [[ -e "/tmp/.X${n}-lock" ]]; do n=$((n - 1)); done
  Xvfb ":${n}" -screen 0 1024x768x24 -nolisten tcp >/dev/null 2>&1 &
  XVFB_PID=$!
  export DISPLAY=":${n}"
  for _ in $(seq 1 20); do [[ -e "/tmp/.X11-unix/X${n}" ]] && return 0; sleep 0.5; done
  echo "Xvfb did not start, so Wine has no display."
}
trap '[[ -n "$XVFB_PID" ]] && kill "$XVFB_PID" 2>/dev/null' EXIT
start_display

# Maxima keeps the download it is working on as "current" in its queue until the files are
# in and the game's installer steps ("touchup") have run. Such a download is resumed, even
# when the game's .exe is already there.
download_unfinished() {
  [[ -f "${MAXIMA_DIR}/download_queue.json" ]] &&
    grep -Eq '"current"[[:space:]]*:[[:space:]]*\{' "${MAXIMA_DIR}/download_queue.json"
}

# Download progress -------------------------------------------------------------
# kyber_cli draws its own progress as one line redrawn in place, which the panel
# console shows as a frozen "(0%)". So kyber_cli writes to a log instead, and
# every PROGRESS_INTERVAL seconds this prints a new line with the bytes on disk,
# the speed, kyber_cli's own percentage when it has one, and any new messages.
human() { numfmt --to=iec-i --suffix=B --format='%.1f' "$1" 2>/dev/null || echo "${1}B"; }
clock() { printf '%02d:%02d:%02d' $(($1 / 3600)) $(($1 % 3600 / 60)) $(($1 % 60)); }
disk_bytes() { local k; k=$(du -sk "$1" 2>/dev/null | cut -f1); echo $((${k:-0} * 1024)); }

DL_LOG="" DL_SHOWN=0 DL_PCT="" DL_FAILED=""
# Print kyber_cli's new complete lines, without its redrawn progress line or colour codes.
# Notes the first "Error when downloading" in DL_FAILED: kyber_cli logs it but keeps running.
flush_download_log() {
  local LC_ALL=C size chunk whole line
  size=$(stat -c %s "$DL_LOG" 2>/dev/null || echo 0)
  ((size > DL_SHOWN)) || return 0
  chunk=$(tail -c +"$((DL_SHOWN + 1))" "$DL_LOG" | head -c "$((size - DL_SHOWN))"; printf x)
  chunk=${chunk%x}
  if [[ "${1:-}" != final ]]; then
    whole=${chunk%[$'\r\n']*}          # keep a partial last line for the next pass
    [[ "$whole" == "$chunk" ]] && return 0
    chunk="${whole}"$'\n'
  fi
  DL_SHOWN=$((DL_SHOWN + ${#chunk}))
  while IFS= read -r line; do
    line=$(printf '%s' "$line" | sed -E 's/\x1b\[[0-9;?]*[A-Za-z]//g; s/[[:space:]]+$//')
    if [[ "$line" =~ \(([0-9]+(\.[0-9]+)?)%\) ]]; then
      DL_PCT=${BASH_REMATCH[1]}
      [[ "$line" == *"Downloading game"* ]] && continue
    fi
    [[ -z "$DL_FAILED" && "$line" == *"Error when downloading"* ]] && DL_FAILED=$SECONDS
    [[ -n "${line//[[:space:]]/}" ]] && echo "  > $line"
  done < <(printf '%s' "$chunk" | tr '\r' '\n')
}

download_game() {
  local pid rc start now bytes last_bytes last_t rate frac bp pct_txt
  DL_LOG=$(mktemp /tmp/kyber-download.XXXXXX) DL_SHOWN=0 DL_PCT="" DL_FAILED=""
  # Run with the server's Wine runtime and prefix: after the files, Maxima runs the
  # game's installer steps ("touchup") in Wine.
  /usr/local/bin/kyber-server --with-wine /opt/kyber/kyber_cli download_game -p "$GAME_DIR" -t "$EA_TOKEN" >"$DL_LOG" 2>&1 </dev/null &
  pid=$!
  start=$SECONDS last_t=$SECONDS last_bytes=$(disk_bytes "$GAME_DIR")
  while kill -0 "$pid" 2>/dev/null; do
    sleep "$PROGRESS_INTERVAL" & wait $! 2>/dev/null
    flush_download_log
    kill -0 "$pid" 2>/dev/null || break
    if [[ -n "$DL_FAILED" ]] && ((SECONDS - DL_FAILED >= 15)); then
      echo "kyber_cli reported an error and is still running; stopping it."
      kill "$pid" 2>/dev/null
      break
    fi
    now=$SECONDS bytes=$(disk_bytes "$GAME_DIR")
    rate=$(((bytes - last_bytes) / ((now - last_t) > 0 ? (now - last_t) : 1)))
    ((rate < 0)) && rate=0
    pct_txt="kyber_cli has not reported a percentage yet"
    if [[ -n "$DL_PCT" ]]; then
      pct_txt="kyber_cli: ${DL_PCT}%"
      # Percentage in hundredths (12.34% -> 1234), so the estimate doesn't jump at each whole percent.
      frac="${DL_PCT#*.}"; [[ "$DL_PCT" == *.* ]] || frac=0
      frac="${frac}00"; bp=$((10#${DL_PCT%%.*} * 100 + 10#${frac:0:2}))
      ((bp > 0 && bp < 10000)) && pct_txt+=", about $(clock $(((now - start) * (10000 - bp) / bp))) left"
    fi
    echo "[download $(clock $((now - start)))] $(human "$bytes") on disk, $(human "$rate")/s, ${pct_txt}"
    last_t=$now last_bytes=$bytes
  done
  wait "$pid"; rc=$?
  flush_download_log final
  [[ -n "$DL_FAILED" && "$rc" == 0 ]] && rc=1
  echo "[download $(clock $((SECONDS - start)))] kyber_cli exited with status ${rc}; $(human "$(disk_bytes "$GAME_DIR")") on disk."
  rm -f "$DL_LOG"
  return "$rc"
}

# 1. Wine runtime and prefix ----------------------------------------------------------
# The game download needs them (see download_game), and the first boot is faster with them.
echo "Preparing the Wine runtime (${WINE_RUNTIME:-proton-ge} ${WINE_VERSION:-bundled}) and Maxima's Wine prefix ..."
/usr/local/bin/kyber-server --with-wine || echo "Wine preparation failed; the server will retry on boot."

# 2. Game files -----------------------------------------------------------------
if [[ -f "${GAME_DIR}/starwarsbattlefrontii.exe" && "${FORCE_GAME_DOWNLOAD:-0}" != "1" ]] && ! download_unfinished; then
  echo "Battlefront II is already in ${GAME_DIR}; skipping the download."
  echo "(Set 'Force Game Download' to 1 and reinstall to download it again.)"
elif [[ -z "${EA_TOKEN:-}" ]] && download_unfinished; then
  echo "An earlier game download did not finish (files or the game's installer steps are missing)."
  echo "Generate a fresh EA token, paste it into 'EA Token' and reinstall right away to resume it."
  exit 1
elif [[ -z "${EA_TOKEN:-}" ]]; then
  echo "EA Token is empty, so the game was not downloaded. Either:"
  echo "  - run 'kyber_cli get_ea_token', paste the token into 'EA Token' and reinstall right away (it expires quickly), or"
  echo "  - upload a Battlefront II install (starwarsbattlefrontii.exe at its root) into '${GAME_FOLDER:-battlefront}' over SFTP."
else
  if download_unfinished; then
    echo "Resuming the unfinished game download in ${GAME_DIR} (files already there are kept) ..."
  else
    echo "Downloading STAR WARS Battlefront II (about 100 GB) into ${GAME_DIR}. This takes a while ..."
  fi
  echo "A progress line follows every ${PROGRESS_INTERVAL} seconds."
  if ! download_game; then
    echo "kyber_cli download_game failed. EA tokens expire quickly: generate a fresh one and reinstall."
    exit 1
  fi
  if [[ ! -f "${GAME_DIR}/starwarsbattlefrontii.exe" ]]; then
    echo "The download finished but starwarsbattlefrontii.exe is not at the root of ${GAME_DIR}."
    exit 1
  fi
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
