# Progress log

Short running log of the build: stage, what was checked, what changed against PLAN.md. Details of the upstream checks are in PLAN.md → *Stage 1 findings*.

## 2026-12-03

**Setup.** Adopted the repo, PII, progress and phone-alert standards. A lab VM was set up for stages 1 to 3, then dropped (and destroyed) at the owner's request: testing happens in production, done by the owner.

**Stage 1: inspect upstream. Done (checked for real).**
- Pulled both images. `registry.kyber.gg/kyber-server:latest` is stale (built 2026-01-23, kyber_cli 1.0.0, commit not in the public repo). ghcr `latest` = stable head 2fd075d "2.0.0-beta10.2", digest `sha256:eb457ca1…6ddb94`, kyber_cli 2.0.0-beta9+1. **Changed:** the yolk builds on ghcr.
- Every path in PLAN.md's source table exists as described. Extra: the base already sets `MAXIMA_DISABLE_WINE_VERIFICATION=1` and `MAXIMA_DISABLE_QRC=1`; it exposes 25200/tcp; WineHQ devel is 11.21 at `/opt/wine-devel/bin/wine` with no wine64.
- kyber_cli accepts `--debug`/`--verbose` before or after `start_server` (open question answered).
- Downloaded, checksum-verified and ran `--version` on 11 runtime builds (latest and pinned for each runtime) inside the base image. **Changed in PLAN.md:** Kron4ek has `sha256sums.txt`; UMU-Proton and GE-Proton use `<tag>-x86_64.tar.gz` only on recent releases (plain `<tag>.tar.gz` before); `latest` needs a per-runtime tag pattern, since plain `sort -V` picks `proton-3.16…` for GE-Proton; Wine 11 builds ship only `wine`, no `wine64`.
- Missing libraries are all for optional Wine DLLs; the yolk installs the Debian ones that exist.

**Stage 2: yolk written; not built or run (owner tests in production).**
- `yolk/Dockerfile`, `yolk/entrypoint.sh`, `yolk/kyber-server`. shellcheck 0.12.0 clean.

**Stage 5 (done before the owner's stage 3 and 4 tests): egg generated.**
- `install.sh`, `tools/egg-variables.json`, `tools/build-egg.py` → `egg-kyber.json` (PLCN_v3). JSON parses, the 16 variables match PLAN.md's table, install.sh is embedded verbatim, image `ghcr.io/stealthx3/kyber-yolk:latest`, author the Stealthx3 no-reply address. Regeneration is idempotent (`--check`).
