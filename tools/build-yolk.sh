#!/bin/bash
# Build both yolk images (:latest and :installer) on KYBER's current server image and smoke-test them.
#   tools/build-yolk.sh            build and test
#   tools/build-yolk.sh --push     then push :latest, :installer and :<git commit>
#   tools/build-yolk.sh --changed  exit 0 if KYBER's image is newer than the published yolk, 1 if not
set -euo pipefail
cd "$(dirname "$0")/.."

BASE=ghcr.io/armchairdevelopers/kyber-server
IMAGE=${IMAGE:-ghcr.io/stealthx3/kyber-yolk}

base_digest() { docker buildx imagetools inspect "$BASE:latest" --format '{{json .Manifest.Digest}}' | tr -d '"'; }
published_digest() {
  docker buildx imagetools inspect "$IMAGE:latest" --format '{{json .Image}}' 2>/dev/null |
    grep -oE '"org.opencontainers.image.base.digest": *"sha256:[0-9a-f]+"' | grep -oE 'sha256:[0-9a-f]+' | head -n1 || true
}

digest=$(base_digest)
[[ "$digest" == sha256:* ]] || { echo "could not read the digest of $BASE:latest" >&2; exit 2; }
if [[ "${1:-}" == --changed ]]; then
  have=$(published_digest)
  echo "KYBER: $digest, published yolk built on: ${have:-unknown}"
  [[ "$digest" != "$have" ]]; exit
fi

build=(docker build --build-arg "KYBER_IMAGE=$BASE@$digest" --build-arg "KYBER_BASE_DIGEST=$digest")
"${build[@]}" --target yolk -t "$IMAGE:latest" yolk/
"${build[@]}" --target installer -t "$IMAGE:installer" yolk/

# Smoke tests as Wings' user, without any login. They can't start the game (that needs an EA account).
smoke() { docker run --rm --user 988:988 --tmpfs /tmp:size=100m --tmpfs /home/container:uid=988,gid=988,exec "$@"; }
echo "smoke: bundled Wine runs"
smoke "$IMAGE:latest" kyber-server --resolve-only
echo "smoke: patch_game reaches EA and a made-up token is refused"
out=$(smoke -e EA_TOKEN=not-a-real-token "$IMAGE:latest" kyber-server --patch-game 2>&1) && { echo "a fake token was accepted?" >&2; exit 1; }
grep -q 'Patching failed' <<<"$out" || { echo "$out" >&2; exit 1; }
echo "smoke: module is readable"
smoke "$IMAGE:latest" test -r /opt/kyber/module/Kyber.dll

if [[ "${1:-}" == --push ]]; then
  tag=$(git rev-parse --short HEAD)
  docker tag "$IMAGE:latest" "$IMAGE:$tag"
  for t in "$tag" installer latest; do docker push "$IMAGE:$t"; done
fi
