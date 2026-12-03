#!/usr/bin/env bash
# inspect-runtimes.sh: stage 1 check of every Wine runtime build PLAN.md relies on.
# For each runtime (latest and one pinned build): download from the release, verify its
# checksum, extract, then report inside the KYBER base image which wine binaries exist,
# what `--version` prints, and which shared libraries are missing.
# Run in the lab guest: scripts/lab.sh run 'bash tools/inspect-runtimes.sh'
set -euo pipefail

BASE_IMAGE="${BASE_IMAGE:-ghcr.io/armchairdevelopers/kyber-server:latest}"
WORK="${WORK:-$HOME/runtime-inspect}"   # outside the synced repo (lab.sh run uses rsync --delete)
mkdir -p "$WORK"

# runtime|repo|tag|asset|checksum file|algorithm
BUILDS=(
  "wine|Kron4ek/Wine-Builds|11.23|wine-11.23-amd64.tar.xz|sha256sums.txt|sha256"
  "wine|Kron4ek/Wine-Builds|11.23|wine-11.23-staging-tkg-amd64-wow64.tar.xz|sha256sums.txt|sha256"
  "wine|Kron4ek/Wine-Builds|11.21|wine-11.21-amd64.tar.xz|sha256sums.txt|sha256"
  "wine-ge|GloriousEggroll/wine-ge-custom|GE-Proton8-26|wine-lutris-GE-Proton8-26-x86_64.tar.xz|wine-lutris-GE-Proton8-26-x86_64.sha512sum|sha512"
  "wine-ge|GloriousEggroll/wine-ge-custom|GE-Proton8-25|wine-lutris-GE-Proton8-25-x86_64.tar.xz|wine-lutris-GE-Proton8-25-x86_64.sha512sum|sha512"
  "proton|Open-Wine-Components/umu-proton|UMU-Proton-11.0-2e|UMU-Proton-11.0-2e-x86_64.tar.gz|UMU-Proton-11.0-2e-x86_64.sha512sum|sha512"
  "proton|Open-Wine-Components/umu-proton|UMU-Proton-10.0-4|UMU-Proton-10.0-4.tar.gz|UMU-Proton-10.0-4.sha512sum|sha512"
  "proton-ge|GloriousEggroll/proton-ge-custom|GE-Proton11-16|GE-Proton11-16-x86_64.tar.gz|GE-Proton11-16-x86_64.sha512sum|sha512"
  "proton-ge|GloriousEggroll/proton-ge-custom|GE-Proton10-25|GE-Proton10-25.tar.gz|GE-Proton10-25.sha512sum|sha512"
  "proton-cachyos|CachyOS/proton-cachyos|cachyos-11.0-20261015-slr|proton-cachyos-11.0-20261015-slr-x86_64.tar.xz|proton-cachyos-11.0-20261015-slr-x86_64.sha512sum|sha512"
  "proton-cachyos|CachyOS/proton-cachyos|cachyos-11.0-20261014-slr|proton-cachyos-11.0-20261014-slr-x86_64.tar.xz|proton-cachyos-11.0-20261014-slr-x86_64.sha512sum|sha512"
)

for row in "${BUILDS[@]}"; do
  IFS='|' read -r runtime repo tag asset sumfile algo <<<"$row"
  url="https://github.com/$repo/releases/download/$tag"
  dir="$WORK/$runtime/${asset%%.tar.*}"
  echo "=== $runtime $tag ($asset)"
  if [ ! -d "$dir" ]; then
    mkdir -p "$WORK/dl"
    curl -fsSL -o "$WORK/dl/$asset" "$url/$asset"
    curl -fsSL -o "$WORK/dl/$asset.sum" "$url/$sumfile"
    want="$(awk -v a="$asset" '$2 == a || $2 == "*"a {print $1}' "$WORK/dl/$asset.sum")"
    [ -n "$want" ] || { echo "  checksum: no line for $asset in $sumfile"; continue; }
    got="$("${algo}sum" "$WORK/dl/$asset" | awk '{print $1}')"
    if [ "$want" != "$got" ]; then echo "  checksum: $algo MISMATCH"; continue; fi
    echo "  checksum: $algo OK"
    mkdir -p "$dir"
    tar -xf "$WORK/dl/$asset" -C "$dir" --strip-components=1
    rm -f "$WORK/dl/$asset"
  else
    echo "  (already extracted)"
  fi
  echo "  top level: $(find "$dir" -mindepth 1 -maxdepth 1 -printf '%f ' | head -c 300)"
  for sub in bin files/bin; do
    [ -d "$dir/$sub" ] || continue
    echo "  $sub/: $(find "$dir/$sub" -maxdepth 1 \( -name 'wine*' -o -name 'proton' \) -printf '%f ' | head -c 300)"
  done
done

# Inside the KYBER base image (the yolk's runtime environment): version and missing libraries.
echo
echo "=== checks inside $BASE_IMAGE"
docker run --rm -v "$WORK:/rt:ro" --entrypoint bash "$BASE_IMAGE" -c '
  export HOME=/tmp WINEDEBUG=-all
  for d in /rt/*/*/; do
    for sub in bin files/bin; do
      for b in wine64 wine; do
        w="$d$sub/$b"; [ -x "$w" ] || continue
        ver="$(timeout 30 "$w" --version 2>&1 | tail -n1)"
        echo "$(basename "$d") $sub/$b -> $ver"
        break
      done
    done
    missing="$(find "$d" \( -path "*/lib*/wine/x86_64-unix/*.so" -o -path "*/lib*/wine/i386-unix/*.so" -o -path "*/bin/wine*" \) -type f 2>/dev/null \
      | while read -r f; do ldd "$f" 2>/dev/null | awk "/not found/ {print \$1}"; done | sort -u | tr "\n" " ")"
    echo "    missing libs: ${missing:-none}"
  done
'
du -sh "$WORK"/* 2>/dev/null | sed "s#$WORK/##"
