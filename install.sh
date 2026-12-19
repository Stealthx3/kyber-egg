#!/bin/bash
# KYBER (Star Wars Battlefront II) install script for Pelican.
# Runs inside the yolk image (it ships kyber_cli and the launcher) with entrypoint bash.
# The server's files are at /mnt/server. Source of truth for the egg: tools/build-egg.py embeds it.
set -uo pipefail

SERVER=/mnt/server
PROGRESS_INTERVAL=5   # seconds between progress lines
STALL_LIMIT=90        # give up on a download pass after this many seconds without data from EA
SETUP_LIMIT=900       # the same for the game's own setup program (it normally needs seconds)

# Headings, so the console always shows what the installer is doing.
stage() { printf '\n\033[1;36m==== %s ====\033[0m\n' "$*"; }

# The running server sees these files at /home/container, and Maxima writes absolute
# paths into its Wine prefix (HOME is /home/container in the image). Point
# /home/container at the server folder so the installer uses the same paths.
if [[ ! -L /home/container ]]; then
  if [[ -e /home/container ]]; then mv /home/container /home/container.image || exit 1; fi
  ln -s "$SERVER" /home/container || exit 1
fi
export HOME=/home/container
# This script deletes outdated files in the game folder, so it must be a real subfolder.
case "${GAME_FOLDER:-battlefront}" in . | .. | */* | .*) echo "Game Folder '${GAME_FOLDER}' is not a usable folder name."; exit 1 ;; esac
GAME_DIR="${HOME}/${GAME_FOLDER:-battlefront}"
STOCK_EXE="${GAME_DIR}/starwarsbattlefrontii.exe"
KYBER_EXE="${GAME_DIR}/kyber_starwarsbattlefrontii.exe"
UNFINISHED="${GAME_DIR}/.kyber-update-unfinished"   # exists while the game files are incomplete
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
# The installer runs as root; give everything it wrote to the owner Wings set on /mnt/server. Also
# after a failed install: a server that worked before must still be able to use its files.
# shellcheck disable=SC2329  # called by the trap below
finish() {
  [[ -n "$XVFB_PID" ]] && kill "$XVFB_PID" 2>/dev/null
  echo "Setting file ownership for the server user ..."
  chown -R --reference="$SERVER" "$SERVER"
}
trap finish EXIT
start_display

# Maxima keeps the download it is working on as "current" in its queue until the files are
# in and the game's installer steps ("touchup") have run. Such a download is resumed, even
# when the game's .exe is already there.
download_unfinished() {
  [[ -e "$UNFINISHED" ]] && return 0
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
# Bytes this container has received, from every network interface but the loopback.
received_bytes() { awk -F'[: ]+' 'NR > 2 { sub(/^ +/, ""); if ($1 != "lo") n += $2 } END { printf "%.0f", n }' /proc/net/dev; }
disk_bytes() { local k; k=$(du -sk "$1" 2>/dev/null | cut -f1); echo $((${k:-0} * 1024)); }

DL_LOG="" DL_SHOWN=0 DL_PCT="" DL_FAILED="" DL_BAD_FILES=0 DL_FINISHED="" DL_SETUP="" DL_BUILD=""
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
    # A single failed file doesn't stop kyber_cli, which then still reports success.
    case "$line" in
      *"- Ele: ZipFileEntry"* | *"to install the game executable Kyber needs"* | "reg: The operation completed"* | *"GetFileVersionInfoSizeExW HACK"*) continue ;;
      *"Downloader error"* | *"File download failed"* | *"Failed to download ("*)
        DL_BAD_FILES=$((DL_BAD_FILES + 1))
        echo "  > A connection to EA dropped (${DL_BAD_FILES} so far). The check after this pass finds the damaged file and downloads it again."
        continue ;;
      *"running touchup"*) DL_SETUP=$SECONDS
        echo "  > All downloads of this pass are done. Running the game's own setup program ..."; continue ;;
      *"Installation finished"*) DL_FINISHED=$SECONDS ;;
    esac
    [[ "$line" == *"Installing game build "* ]] && DL_BUILD=${line##*Installing game build }
    [[ -n "${line//[[:space:]]/}" ]] && echo "  > $line"
    # kyber_cli writes a message right behind its progress line; put each on a line of its own.
  done < <(printf '%s' "$chunk" | tr '\r' '\n' | sed -E 's/\[20[0-9]{2}-[0-9]{2}-[0-9]{2} [0-9:]{8}\] \[/\n&/g')
}

# Wings limits an install container to about 1 GB of memory, and downloaded data that still has to be
# written to the disk counts. When EA sends faster than the disk writes, the kernel would kill
# kyber_cli and every file in progress would be lost. So pause it whenever that backlog reaches a
# third of the limit, until the disk has caught up.
PAUSED=/tmp/kyber-paused
memory_guard() {
  local pid=$1 limit stat backlog
  if [[ -r /sys/fs/cgroup/memory.max ]]; then
    limit=$(cat /sys/fs/cgroup/memory.max) stat=/sys/fs/cgroup/memory.stat
  elif [[ -r /sys/fs/cgroup/memory/memory.limit_in_bytes ]]; then
    limit=$(cat /sys/fs/cgroup/memory/memory.limit_in_bytes) stat=/sys/fs/cgroup/memory/memory.stat
  fi
  # No limit, or more than 64 GB: nothing to guard.
  [[ "${limit:-max}" =~ ^[0-9]+$ ]] && ((${#limit} < 18 && limit < 68719476736)) && [[ -r "$stat" ]] || return 0
  while kill -0 "$pid" 2>/dev/null; do
    backlog=$(awk '$1 ~ /^(file_dirty|file_writeback|total_dirty|total_writeback)$/ { n += $2 } END { printf "%.0f", n }' "$stat")
    if [[ ! -e "$PAUSED" ]] && ((backlog > limit / 3)); then
      touch "$PAUSED"; kill -STOP "$pid" 2>/dev/null
    elif [[ -e "$PAUSED" ]] && ((backlog < limit / 8)); then
      kill -CONT "$pid" 2>/dev/null; rm -f "$PAUSED"
    fi
    sleep 0.2
  done
  rm -f "$PAUSED"
}
# A paused process only acts on a stop request once it continues.
end_process() { kill "$1" 2>/dev/null; kill -CONT "$1" 2>/dev/null; }

# download_game TOKEN
download_game() {
  local pid rc start now bytes last_t rx_mark rate frac bp pct_txt idle idle_since rx last_rx bp0="" t0=0 ended=""
  DL_LOG=$(mktemp /tmp/kyber-download.XXXXXX) DL_SHOWN=0 DL_PCT="" DL_FAILED="" DL_BAD_FILES=0 DL_FINISHED="" DL_SETUP="" DL_BUILD=""
  # Run with the server's Wine runtime and prefix: after the files, Maxima runs the
  # game's installer steps ("touchup") in Wine.
  /usr/local/bin/kyber-server --with-wine /opt/kyber/kyber_cli download_game -p "$GAME_DIR" -t "$1" >"$DL_LOG" 2>&1 </dev/null &
  pid=$!
  rm -f "$PAUSED"; memory_guard "$pid" &
  start=$SECONDS last_t=$SECONDS idle_since=$SECONDS last_rx=$(received_bytes) rx_mark=$last_rx
  while kill -0 "$pid" 2>/dev/null; do
    sleep "$PROGRESS_INTERVAL" & wait $! 2>/dev/null
    flush_download_log
    kill -0 "$pid" 2>/dev/null || break
    if [[ -n "$DL_FAILED" ]] && ((SECONDS - DL_FAILED >= 15)); then
      echo "kyber_cli reported an error and is still running; stopping it."
      end_process "$pid"
      break
    fi
    # After a dropped connection kyber_cli's byte count never matches again, so it waits forever
    # although everything has run.
    if [[ -n "$DL_FINISHED" ]] && ((SECONDS - DL_FINISHED >= 15)); then
      ended=yes; end_process "$pid"; break
    fi
    now=$SECONDS bytes=$(disk_bytes "$GAME_DIR")
    rx=$(received_bytes)
    rate=$(((rx - last_rx) / ((now - last_t) > 0 ? (now - last_t) : 1)))
    ((rate < 0)) && rate=0
    if [[ -n "$DL_SETUP" ]]; then
      echo "[setup    $(clock $((now - DL_SETUP)))] The game's own setup program is running; nothing is being downloaded."
      if ((now - DL_SETUP >= SETUP_LIMIT)); then
        echo "The setup program has not finished after $((SETUP_LIMIT / 60)) minutes; stopping it."
        end_process "$pid"; DL_FAILED=$now; break
      fi
      last_t=$now last_rx=$rx
      continue
    fi
    # kyber_cli has no timeout: when a connection to EA goes silent without closing, it waits for
    # that file forever. Its percentage can even say 100% then, because it counts the bytes of a
    # dropped connection twice. So watch what really arrives (1 MiB allows for other traffic).
    if ((rx - rx_mark >= 1048576)) || [[ -e "$PAUSED" ]]; then rx_mark=$rx idle_since=$now; fi
    idle=$((now - idle_since))
    if ((idle >= STALL_LIMIT)); then
      echo "No data from EA for ${idle} seconds: a connection hangs, so some files are not finished. Stopping this pass;"
      echo "the check that follows finds those files, and only they are downloaded again."
      DL_BAD_FILES=$((DL_BAD_FILES + 1)); ended=yes; end_process "$pid"; break
    fi
    pct_txt="kyber_cli has not reported a percentage yet"
    if [[ -n "$DL_PCT" ]]; then
      pct_txt="${DL_PCT}%"
      # Percentage in hundredths (12.34% -> 1234), so the estimate doesn't jump at each whole percent.
      frac="${DL_PCT#*.}"; [[ "$DL_PCT" == *.* ]] || frac=0
      frac="${frac}00"; bp=$((10#${DL_PCT%%.*} * 100 + 10#${frac:0:2}))
      if ((bp >= 10000)); then pct_txt="almost done, finishing the last files"
      else
        # Files that were already there count at once: estimate from what this pass added since.
        [[ -z "$bp0" ]] && bp0=$bp t0=$now
        ((bp > bp0)) && pct_txt+=", about $(clock $(((now - t0) * (10000 - bp) / (bp - bp0)))) left"
      fi
    fi
    [[ -e "$PAUSED" ]] && pct_txt+="; paused for a moment, the disk is still writing"
    ((idle >= 10)) && pct_txt+="; WAITING: no data from EA for ${idle}s (giving up on this pass at ${STALL_LIMIT}s)"
    echo "[download $(clock $((now - start)))] $(human "$bytes") on disk, receiving $(human "$rate")/s, ${pct_txt}"
    last_t=$now last_rx=$rx
  done
  wait "$pid" 2>/dev/null; rc=$?
  [[ -n "$ended" ]] && rc=0
  flush_download_log final
  [[ -n "$DL_FAILED" && "$rc" == 0 ]] && rc=1
  echo "[download $(clock $((SECONDS - start)))] kyber_cli exited with status ${rc}; $(human "$(disk_bytes "$GAME_DIR")") on disk."
  rm -f "$DL_LOG"
  return "$rc"
}

# 1. Wine runtime and prefix ----------------------------------------------------------
# The game download needs them (see download_game), and the first boot is faster with them.
if [[ "${FORCE_GAME_DOWNLOAD:-0}" == "1" && -d "${MAXIMA_DIR}/wine/prefix" ]]; then
  echo "Force Game Download is 1: starting with a new Wine prefix."
  rm -rf "${MAXIMA_DIR:?}/wine/prefix"
fi
stage "STEP 1 of 4: PREPARING WINE"
echo "Preparing the Wine runtime (${WINE_RUNTIME:-proton-ge} ${WINE_VERSION:-bundled}) and Maxima's Wine prefix ..."
/usr/local/bin/kyber-server --with-wine || echo "Wine preparation failed; the server will retry on boot."

# 2. EA login and KYBER's game executable ------------------------------------------------
# KYBER runs its own build of the game's .exe (see kyber-server). Getting it first also checks
# the EA login before any game file is touched.
AUTH_FILE="${MAXIMA_DIR}/auth.toml"
# Left over when an install is stopped during the download: the login that can be renewed (see below).
[[ -f "${AUTH_FILE}.keep" ]] && mv -f "${AUTH_FILE}.keep" "$AUTH_FILE"
stage "STEP 2 of 4: EA LOGIN AND KYBER'S GAME EXECUTABLE"
EA_LOGIN=""
while IFS= read -r line; do
  case "$line" in KYBER_EA_LOGIN=*) EA_LOGIN=${line#*=} ;; *) echo "$line" ;; esac
done < <(/usr/local/bin/kyber-server --patch-game 2>&1)

# The access token of the saved EA login (patch_game has just renewed it).
saved_access_token() {
  awk -F' = ' '
    $1 == "selected" { gsub(/"/, "", $2); want = $2 }
    /^\[accounts\./ { id = $0; gsub(/^\[accounts\."?|"?\]$/, "", id) }
    $1 == "access_token" { gsub(/"/, "", $2); token[id] = $2 }
    END { print token[want] }' "$AUTH_FILE" 2>/dev/null
}

# Maxima only compares file sizes, so on its own it keeps a file whose content changed but whose
# size did not. Remove what would be missed: everything except the .cas archives (about 1 GB each,
# whose size does change), so an update doesn't download the whole game again.
# (Only used when EA's checksums can't be read; see verify_game.)
remove_outdated_files() {
  [[ -e "$UNFINISHED" ]] && remove_rewritten_files
  find "$GAME_DIR" -type f ! -name '*.cas' ! -path "${KYBER_EXE}*" ! -path "$UNFINISHED" -delete
}

# After an interrupted or faulty pass the size shows which new files are incomplete, but not for a
# file that existed before: Maxima sets its full size first and then overwrites it. $UNFINISHED is
# as old as the pass and lists the files that existed then.
start_pass() { find "$GAME_DIR" -type f ! -path "$UNFINISHED" > /tmp/kyber-files; cat /tmp/kyber-files > "$UNFINISHED"; sleep 1; }
remove_rewritten_files() {
  local path since born
  since=$(stat -c %Y "$UNFINISHED")
  while IFS= read -r -d '' path; do
    if [[ -s "$UNFINISHED" ]]; then
      grep -qxF -- "$path" "$UNFINISHED" || continue
    else
      # Written by an earlier version of this script, without the list: go by the creation time.
      born=$(stat -c %W "$path" 2>/dev/null)
      ((${born:-0} >= since)) && continue
    fi
    rm -f -- "$path"
  done < <(find "$GAME_DIR" -type f -newer "$UNFINISHED" ! -path "${KYBER_EXE}*" -print0)
}

# Game data written since the current pass began.
files_written() { find "$GAME_DIR" -type f -newer "$UNFINISHED" \( -path "$GAME_DIR/Data/*" -o -path "$GAME_DIR/Patch/*" -o -path "$STOCK_EXE" \) | wc -l; }

# EA's download is one large zip file, and its index holds the size and CRC-32 of every game file.
# This prints the zip's address: kyber_cli logs it in debug mode before it downloads anything. It
# runs with an empty folder and its own Maxima folder, and is stopped as soon as the address is
# there. The address is signed, so it is never shown.
game_zip_url() {
  local work pid url=""
  work=$(mktemp -d "${SERVER}/.kyber-probe.XXXXXX") || return 1
  mkdir "$work/game"
  (cd /opt/kyber && XDG_DATA_HOME="$work/data" exec ./kyber_cli --debug --verbose download_game -p "$work/game" -t "$1") >"$work/log" 2>&1 </dev/null &
  pid=$!
  for _ in $(seq 1 600); do
    url=$(grep -aoE 'URL: https?://[^ ]+' "$work/log" | head -n1 | cut -d' ' -f2)
    [[ -n "$url" ]] && break
    kill -0 "$pid" 2>/dev/null || break
    sleep 0.1
  done
  kill -KILL "$pid" 2>/dev/null; wait "$pid" 2>/dev/null
  rm -rf "$work"
  [[ -n "$url" ]] && printf '%s' "$url"
}

# verify_game TOKEN: compare every game file with EA's checksums and delete the wrong ones, so the
# next download pass fetches exactly those. 0: all files are right, 1: something has to be
# downloaded, 2: the checksums can't be read.
verify_game() {
  local url rc
  echo "[verify] Asking EA for the list of game files and their checksums ..."
  url=$(game_zip_url "$1") || { echo "EA's file list could not be read, so the checksums can't be checked."; return 2; }
  KYBER_ZIP_URL="$url" python3 -I "$VERIFY_PY" "$GAME_DIR" "$PROGRESS_INTERVAL"; rc=$?
  ((rc == 0 || rc == 1)) && return "$rc"
  return 2
}
VERIFY_PY=$(mktemp /tmp/kyber-verify.XXXXXX)
cat > "$VERIFY_PY" <<'PY'
import io, json, os, sys, time, urllib.request, zipfile, zlib

game, interval = sys.argv[1], float(sys.argv[2])
url = os.environ.pop("KYBER_ZIP_URL")
CACHE = "/tmp/kyber-verified.json"   # files already found right in this install


def say(text):
    print(text, flush=True)


def size(n):
    for unit in ("B", "KiB", "MiB", "GiB"):
        if n < 1024 or unit == "GiB":
            return f"{n:.0f}{unit}" if unit == "B" else f"{n:.1f}{unit}"
        n /= 1024


def clock(s):
    s = int(s)
    return f"{s // 3600:02d}:{s % 3600 // 60:02d}:{s % 60:02d}"


class Remote(io.RawIOBase):
    """The zip on EA's server, read by range requests (zipfile only needs its index)."""

    def __init__(self):
        with self.ask(urllib.request.Request(url, method="HEAD")) as r:
            self.length = int(r.headers["Content-Length"])
        self.pos = 0

    def ask(self, request):
        for attempt in range(5):
            try:
                return urllib.request.urlopen(request, timeout=60)
            except OSError:
                if attempt == 4:
                    raise
                time.sleep(2)

    def seekable(self):
        return True

    def readable(self):
        return True

    def tell(self):
        return self.pos

    def seek(self, offset, whence=0):
        self.pos = offset + (0, self.pos, self.length)[whence]
        return self.pos

    def read(self, n=-1):
        end = self.length if n is None or n < 0 else min(self.length, self.pos + n)
        if end <= self.pos:
            return b""
        for attempt in range(5):
            req = urllib.request.Request(url, headers={"Range": f"bytes={self.pos}-{end - 1}"})
            with self.ask(req) as r:
                if r.status != 206:
                    raise OSError("no range support")
                try:
                    data = r.read()
                except OSError:
                    data = b""
            if len(data) == end - self.pos:
                self.pos = end
                return data
        raise OSError("incomplete answer")


def main():
    say("[verify] Reading EA's file list ...")
    entries = [e for e in zipfile.ZipFile(Remote()).infolist() if not e.is_dir()]
    if not entries:
        raise ValueError("empty file list")
    for e in entries:
        if e.filename.startswith("/") or ".." in e.filename.split("/"):
            raise ValueError("unexpected file name")
    try:
        with open(CACHE) as f:
            known = json.load(f)
    except (OSError, ValueError):
        known = {}

    def stamp(st, e):
        return [st.st_size, st.st_mtime_ns, e.CRC]

    wrong, missing, todo = [], [], []
    for e in entries:
        path = os.path.join(game, e.filename)
        try:
            st = os.stat(path)
        except FileNotFoundError:
            missing.append(e)
            continue
        if st.st_size != e.file_size:
            wrong.append((e, "wrong size"))
        elif known.get(e.filename) != stamp(st, e):
            todo.append((e, st))

    total = sum(e.file_size for e, _ in todo)
    say(f"[verify] EA lists {len(entries)} files ({size(sum(e.file_size for e in entries))}).")
    if todo:
        say(f"[verify] Checking {len(todo)} file(s) on disk ({size(total)}) against EA's checksums; nothing is downloaded in this step.")
    start = last = time.monotonic()
    done = last_done = 0

    def progress(n):
        now = time.monotonic()
        rate = (done - last_done) / max(now - last, 0.001)
        pct = 100 * done / total if total else 100
        left = f", about {clock((total - done) * (now - start) / done)} left" if 0 < done < total else ""
        say(f"[verify {clock(now - start)}] {size(done)} of {size(total)} checked, {size(rate)}/s, {pct:.2f}%, "
            f"file {n} of {len(todo)}, {len(wrong)} damaged or outdated{left}")
        return now, done

    for n, (e, st) in enumerate(todo, 1):
        crc = 0
        with open(os.path.join(game, e.filename), "rb") as f:
            while block := f.read(4 << 20):
                crc = zlib.crc32(block, crc)
                done += len(block)
                if time.monotonic() - last >= interval:
                    last, last_done = progress(n)
        if crc == e.CRC:
            known[e.filename] = stamp(st, e)
        else:
            wrong.append((e, "wrong content"))
    if todo:
        progress(len(todo))
    with open(CACHE, "w") as f:
        json.dump(known, f)

    for e, why in wrong[:20]:
        say(f"  > {why}: {e.filename}")
    if len(wrong) > 20:
        say(f"  > ... and {len(wrong) - 20} more")
    for e, _ in wrong:
        os.remove(os.path.join(game, e.filename))
    fetch = missing + [e for e, _ in wrong]
    if fetch:
        say(f"[verify] RESULT: {len(entries) - len(fetch)} files are right, {len(wrong)} damaged or outdated, "
            f"{len(missing)} missing. To download: {size(sum(e.compress_size for e in fetch))}.")
        return 1
    # Archives that are no longer part of the game.
    listed = {e.filename for e in entries}
    for top in ("Data", "Patch"):
        for folder, _, names in os.walk(os.path.join(game, top)):
            for name in names:
                path = os.path.join(folder, name)
                if os.path.relpath(path, game) not in listed:
                    say(f"  > no longer part of the game, removed: {os.path.relpath(path, game)}")
                    os.remove(path)
    say(f"[verify] RESULT: all {len(entries)} files match EA's checksums.")
    return 0


try:
    sys.exit(main())
except Exception as e:   # never with the address in the message
    say(f"[verify] The check could not be finished ({type(e).__name__}).")
    sys.exit(2)
PY

# Check, download what is missing or wrong, and repeat until every file matches. Maxima itself only
# compares sizes, and it retries a dropped connection by appending to the half-written file.
# Even when nothing is missing one pass runs, for the game's own setup program.
download_until_complete() {
  local pass written check rc
  stage "STEP 3 of 4: VERIFYING THE GAME FILES ON DISK"
  if [[ -z "$(find "$GAME_DIR" -type f ! -path "${KYBER_EXE}*" ! -path "$UNFINISHED" -print -quit)" ]]; then
    echo "The game folder is empty, so there is nothing to check yet."
  else
    verify_game "$1"; check=$?
    ((check == 2)) && { echo "Falling back to file sizes."; remove_outdated_files; }
  fi
  for pass in 1 2 3 4 5 6; do
    if ((pass == 1)); then stage "STEP 4 of 4: DOWNLOADING MISSING GAME FILES"
    else stage "STEP 4 of 4: DOWNLOADING AGAIN (pass ${pass}, only what was missing or damaged)"; fi
    start_pass
    download_game "$1"; rc=$?
    if ((rc == 137)); then
      # Killed by the kernel. Wings limits an install container to 1 GB by default, and data waiting
      # to be written to a slow disk counts. The finished files are fine, so carry on.
      echo "kyber_cli was killed, most likely because the install container reached its memory limit (the disk can't"
      echo "keep up with the download). Continuing with what is missing. If this keeps happening, raise"
      echo "'installer_limits: memory' in the Wings config, or the server's own memory limit."
      sync -f "$GAME_DIR"; DL_BAD_FILES=$((DL_BAD_FILES + 1))
    elif ((rc != 0)); then return 1; fi
    stage "STEP 4 of 4: VERIFYING THE DOWNLOAD (after pass ${pass})"
    written=$(files_written)
    verify_game "$1"; check=$?
    if ((check == 0)); then return 0; fi
    if ((check == 2)); then
      if ((DL_BAD_FILES == 0 && written == 0)); then echo "Nothing was left to download, so the files have the right sizes."; return 0; fi
      ((DL_BAD_FILES)) && remove_rewritten_files
    fi
  done
  echo "Some game files are still wrong after ${pass} passes."
  return 1
}

# 3. Game files -----------------------------------------------------------------
if [[ -z "$EA_LOGIN" ]]; then
  if [[ -n "${EA_TOKEN:-}" ]]; then
    stage "NOT REINSTALLED: THE EA LOGIN DID NOT WORK"
    echo "The reason is in step 2 above. EA tokens expire quickly: run 'kyber_cli get_ea_token' again,"
    echo "paste the new token into 'EA Token' and reinstall right away. No game files were changed."
    exit 1
  elif download_unfinished; then
    echo "An earlier game download did not finish (files or the game's installer steps are missing)."
    echo "Generate a fresh EA token, paste it into 'EA Token' and reinstall right away to resume it."
    exit 1
  fi
  if [[ -f "$STOCK_EXE" ]]; then
    stage "NOT REINSTALLED: NO EA LOGIN"
    echo "The game files were neither checked nor changed. Run 'kyber_cli get_ea_token', paste the token into"
    echo "'EA Token' and reinstall right away. (Game files you uploaded yourself can be used without this: just start the server.)"
    exit 1
  fi
  echo "Without an EA login the game can't be downloaded or updated. Either:"
  echo "  - run 'kyber_cli get_ea_token', paste the token into 'EA Token' and reinstall right away (it expires quickly), or"
  echo "  - upload an up-to-date Battlefront II install into '${GAME_FOLDER:-battlefront}' over SFTP, with KYBER's"
  echo "    kyber_starwarsbattlefrontii.exe next to starwarsbattlefrontii.exe (the KYBER Launcher puts it there)."
else
  if [[ "$EA_LOGIN" == token ]]; then DL_TOKEN="$EA_TOKEN"; else DL_TOKEN="$(saved_access_token)"; fi
  if [[ "${FORCE_GAME_DOWNLOAD:-0}" == "1" ]]; then
    echo "Force Game Download is 1: deleting the old game files; everything is downloaded again (about 100 GB)."
    find "$GAME_DIR" -mindepth 1 ! -path "${KYBER_EXE}*" ! -path "$UNFINISHED" -delete
  fi
  # download_game replaces the saved login with one that can't be renewed: keep ours.
  cp -p "$AUTH_FILE" "${AUTH_FILE}.keep" 2>/dev/null
  download_until_complete "$DL_TOKEN"; rc=$?
  [[ -f "${AUTH_FILE}.keep" ]] && mv -f "${AUTH_FILE}.keep" "$AUTH_FILE"
  if ((rc != 0)); then
    stage "INSTALL FAILED"
    echo "The game download failed. Reinstall to continue it; if the EA login is refused, set a fresh EA Token first."
    exit 1
  fi
  if [[ ! -f "$STOCK_EXE" ]]; then
    echo "The download finished but starwarsbattlefrontii.exe is not at the root of ${GAME_DIR}."
    exit 1
  fi
  echo "${DL_BUILD:-unknown}" > "${GAME_DIR}/.kyber-game-build"
  rm -f "$UNFINISHED"
fi

# 4. Example map rotation (used only when the Map Rotation variable is empty) ------------
if [[ ! -f "${SERVER}/maprotation.txt" ]]; then
  cat > "${SERVER}/maprotation.txt" <<'ROT'
# One entry per line: Mode;MapPath   (lines starting with # are ignored)
# Leave every line commented out to use KYBER's default (Heroes vs Villains on Geonosis),
# or paste a rotation exported from the KYBER Launcher into the "Map Rotation" variable instead.
#HeroesVersusVillains;S5_1/Levels/MP/Geonosis_01/Geonosis_01
ROT
fi

stage "KYBER INSTALL COMPLETE"
echo "KYBER install complete."
exit 0
