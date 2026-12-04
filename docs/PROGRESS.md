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

**Build and publish (host build; owner asked for it).**
- `docker build` succeeded (one BuildKit warning: constant `--platform` in FROM, intended). Pushed `ghcr.io/stealthx3/kyber-yolk:latest` and `:d421cf1`, digest `sha256:449bd497810dbeca36af54d40cf25f556d3a48ecc3f822ecea98a4a98ad23bac`, linked to github.com/Stealthx3/kyber-egg.
- Smoke tests as uid 988 with a 100 MB /tmp and a 988-owned home: all three bundled builds print their version (GE-Proton11-16 → wine-11.0 Staging, Wine-GE → 8.0-3001, WineHQ 11.21); module readable; clear errors for missing EA_EMAIL, a ':' in EA_PASSWORD and a missing game; a bogus WINE_VERSION falls back with a warning; `wine latest` (11.23), `wine 11.21` and `proton-cachyos latest` download, verify and cache, and a second boot reuses the cache; the Wine prefix is created as uid 988.
- Test pitfalls (not bugs): Docker tmpfs is noexec, and a named volume copies the image's 700 /home/container on first mount. Wings bind-mounts a 988-owned directory, so neither applies there.
- Not yet run: socat relay, the full kyber-server start, the game install, `Kyber started`.

**First production install (owner).** The panel showed only `bash: /mnt/install/install.sh: Permission denied`. Cause: Wings starts the install container with the image's own user (`container`, uid 1000), and `/mnt/install` is readable by root only. Reproduced locally with a root-only 0700 install mount, then fixed with a root `installer` build stage (tag `:installer`, shares every layer with `:latest`), the egg's install container pointed at it, and a final `chown -R --reference=/mnt/server`. The same simulation with the new tag prints the full install output and leaves every file owned by the server folder's owner. Runtime console output is unchanged: the server container still runs as Wings' user.

**Second production install (owner): still "Permission denied".** Read Wings' source: the install container gets no user (so it runs as the image's default), with a TTY and `/mnt/install` mounted read-only from a 0700 root directory; server containers always get `User` = Wings' uid. Pelican's importer updates an existing egg by UUID, including its install container. The likeliest cause is that the panel still used `:latest` (egg not re-imported, or the old egg kept). Fix: `:latest` now defaults to root as well, so either tag installs. Simulated with Wings' install options (TTY, dropped capabilities, no-new-privileges, read-only 0700 mount): both tags install; the server still starts as 988.

**Third production install (owner): download works, touchup failed.** The game download reached 99.99% in about 262 s, then Maxima's post-download "touchup" ran Wine in `/home/container/.local/share/maxima/wine/prefix`, which doesn't exist in the install container, and the download ended with an error. Fix: the installer links /home/container to /mnt/server (so every path Maxima stores matches the running server), runs `kyber-server --with-wine` to pick the runtime and create the prefix, and runs `kyber_cli download_game` through it. Also added a progress line every 5 seconds. Simulated with a fake kyber_cli that writes data, redraws a percentage like the real one and runs a command in Wine from the prefix: progress lines every 5 s, touchup runs, all files end up owned by 988, and a boot as 988 reuses the prefix.

**VM lab: first full run, working.** The owner asked to test in a VM until the egg works. Lab guest `lab-kyber-main` (Debian 13, 8 vCPU, 16 GB, 220 GB in VMDisks) runs the Pelican panel in Docker and Wings v1.0.0-rc.4, set up by `scripts/provision.sh` and `scripts/lab-pelican.sh` (see docs/LAB.md). The owner entered their own EA login, EA token and KYBER token in the lab panel.
- Install without a token: passes, the Wine prefix is created.
- Install with the token: about 90 GiB at about 27 MiB/s in 65 minutes, progress line every 5 s. Then it hung at 100.00%: the touchup failed with "prefix is not owned by you" (the token-less install had chowned it to 988; the installer runs as root) and kyber_cli never exited. Fixed: the installer chowns Maxima's folder to itself first, and stops kyber_cli after "Error when downloading!".
- Reinstall: the download resumed at once, the touchup ran, then failed with no display. Fixed with Xvfb and an XDG_RUNTIME_DIR in the installer. Next reinstall: `Download complete`, `KYBER install complete.` in about 1 minute.
- First start: Kyber.dll crashed on injection in msvcp140. Cause: the touchup installs the VC++ 2015 runtime, too old for Kyber.dll. Fixed with a builtin DLL override for msvcp140 and vcruntime140; also copied GE-Proton's vkd3d DLLs into the prefix (d3d11 failed to load without them).
- **Found a credential leak:** `--verbose` made kyber_cli print the EA email and password in the console. Fixed with a redaction filter and `--verbose` only in debug mode; checked with 0 leaked lines over three starts. A first awk-based filter held output back (mawk buffers pipe input), which also kept the panel at "Starting"; replaced with a bash line filter.
- **Result:** `Kyber started`, server management gateway connected, four KYBER proxy connections, listening on 25200 (relay from panel port 27015), Geonosis Heroes vs Villains loaded. The panel shows Running with a live console. A restart stops and starts cleanly.
- Not yet checked: the server in KYBER's in-game browser and a player joining.

**Console commands and clean stop (owner's request).** kyber_cli doesn't read stdin, so panel commands did nothing; KYBER's module exposes `kyber_interface.Common/RunCommand` on its interface port (source: ArmchairDevelopers/Kyber, branch ver/beta11). The launcher now stays running, forwards console lines to that call (gRPC over HTTP/2 by curl, frame built in bash) and runs an ordered stop on SIGINT/SIGTERM or `stop`. Checked locally with a fake kyber_cli: gRPC frame bytes correct, `help` works, credentials stay hidden; both stop paths exit 0 (40 s on the fallback path, since the fake ignores Wine's close request). A first version ran the stop inside the signal trap, which bash cut off when `read -t` timed out; the trap now only sets a flag. Not yet checked against the real game: the command result, and whether the game closes on Wine's request.
