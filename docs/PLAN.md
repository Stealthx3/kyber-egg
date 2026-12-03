# KYBER Pelican Egg & Yolk: Build Plan

Dec 3, 2026 · @Stealthx3

## Goal and scope

Claude Code builds, tests and ships a Pelican egg plus a custom yolk that runs a KYBER dedicated server for STAR WARS Battlefront II (2017) on Proton-GE's Wine, on any port the panel assigns.

- **In scope:** the yolk image (Dockerfile, entrypoint, launcher), the egg JSON (PLCN\_v3), the install script, a README, and real tests on the build host.
- **Out of scope:** changing KYBER itself, Windows hosts, and the KYBER Launcher side (map rotation export, mod collections, server moderation).
- **Runtime decision:** default to a bundled GE-Proton build, and let the panel switch to Wine, Wine-GE, Proton (UMU-Proton), GE-Proton or CachyOS Proton, at any specific version, through environment variables.
- **Starting point:** this session researched KYBER's source and drafted a first egg and yolk (kyber-pelican-egg.zip). Claude Code may use that draft as a reference, but this plan is the spec.

## What KYBER's source tells us

KYBER is open source, and its code differs from its help-center docs in several places that matter here. Where they disagree, follow the code.

| Topic | What the code does | Where |
| --- | --- | --- |
| Official server image | Debian 13, winehq-devel, Wine-GE `wine-lutris-GE-Proton8-26` in /home/kyber/wine, runs as root. kyber\_cli, librust\_lib.so, maxima-bootstrap and wine-helper.exe live in /opt/kyber. The module (Kyber.dll, vivoxsdk.dll, ca\_root.pem, VanillaBundleAggregation.kb) is in /root/.local/share/kyber/module. Exposes 25200. | CLI/docker/Dockerfile |
| Image registry | Pushed to ghcr.io/armchairdevelopers/kyber-server (the `latest` tag comes from the stable branch). The docs use registry.kyber.gg/kyber-server:latest, but that tag is stale (checked 2026-12-03): built 2026-01-23 with kyber\_cli 1.0.0, from a commit not in the public repo. ghcr `latest` is stable's head (2fd075d, "2.0.0-beta10.2", built 2026-11-10, kyber\_cli reports 2.0.0-beta9+1), so the yolk builds on ghcr. | .github/workflows/deploy-cli.yaml |
| Module source | Pulled from KYBER's private S3 at image build time. The CLI skips module auto-update on Linux, so the official image is the only public source. | deploy-cli.yaml, CLI/lib/command\_runner.dart |
| Start command | `kyber_cli start_server --show-console --credentials=<user:pass> --token <kyber token> --game-path /mnt/battlefront/starwarsbattlefrontii.exe --verbose`. The official entrypoint also copies vivoxsdk.dll into the game folder and runs `winecfg`. | CLI/docker/entrypoint.sh |
| Dedicated-server gate | Refuses to run unless KYBER\_BYPASS\_DOCKER\_I\_REALLY\_KNOW\_WHAT\_I\_AM\_DOING is set. | CLI/lib/commands/start\_server\_command.dart |
| Server env vars | KYBER\_SERVER\_NAME, KYBER\_SERVER\_DESCRIPTION, KYBER\_SERVER\_PASSWORD, KYBER\_SERVER\_MAX\_PLAYERS, KYBER\_MAP\_ROTATION, KYBER\_MOD\_FOLDER. An empty KYBER\_MOD\_FOLDER counts as set and errors out. | start\_server\_command.dart |
| Map rotation | Base64 of plain-text lines `Mode;MapPath`, not a JSON array as the docs say. The `--rotation-file` flag has a variable-shadowing bug, so use the env var only. Default when empty: HeroesVersusVillains on Geonosis\_01. | start\_server\_command.dart |
| Credentials | Split on ':' into exactly two parts, so the EA password cannot contain a colon. EA\_TOKEN is used only by `kyber_cli download_game -p <dir> -t <token>`. | start\_server\_command.dart, download\_game.dart |
| Other CLI options | `--startup-commands <file>`, `--mod-folder`, `--interface-port` (local gRPC between CLI and module, random by default), top-level `--debug` and `--verbose`. | same |
| Done signal | Logs `Kyber started` when the game requests its license, after injection. | start\_server\_command.dart |
| Maxima paths | Helper binaries are found via /proc/self/exe, so the working directory doesn't matter. Data lives in $XDG\_DATA\_HOME or $HOME/.local/share/maxima, and the Wine prefix is …/maxima/wine/prefix. | Maxima: maxima-lib/src/util/native.rs, unix/wine.rs |
| Native lib loading | flutter\_rust\_bridge 2.11.1 loads librust\_lib.so from FRB\_DART\_LOAD\_EXTERNAL\_LIBRARY\_NATIVE\_LIB\_DIR when that is set. | frb\_dart/lib/src/loader/\_io.dart |

## Yolk design

The yolk is a thin layer on KYBER's official image. It adds Pelican's conventions and points Maxima at a pinned Proton-GE Wine build instead of the bundled Wine-GE.

### Base and Pelican conventions

- `ARG KYBER_IMAGE=ghcr.io/armchairdevelopers/kyber-server:latest`, `FROM --platform=linux/amd64`. (registry.kyber.gg serves an older 1.0 build; see the source table.)
- Install tini, iproute2, tzdata, ca-certificates, curl, git, xz-utils and socat (curl and git fetch and resolve runtime builds at boot).
- Copy the module from /root/.local/share/kyber/module to /opt/kyber/module and `chmod -R a+rX` /opt/kyber and /home/kyber. Wings runs the container as an unprivileged uid (988 by default), which can't read /root.
- `useradd -m -d /home/container container`. Set ENV USER=container and HOME=/home/container, WORKDIR /home/container, STOPSIGNAL SIGINT, ENTRYPOINT tini -g --, CMD /entrypoint.sh.
- ENV FRB\_DART\_LOAD\_EXTERNAL\_LIBRARY\_NATIVE\_LIB\_DIR=/opt/kyber/, LD\_LIBRARY\_PATH=/opt/kyber, KYBER\_BYPASS\_DOCKER\_I\_REALLY\_KNOW\_WHAT\_I\_AM\_DOING=1 and MAXIMA\_DISABLE\_WINE\_VERIFICATION=1. That last one stops Maxima from downloading its own Proton at runtime.
- Record the base image's bundled Wine-GE (its MAXIMA\_WINE\_COMMAND) and WineHQ devel binary paths as ENV vars for the wine-ge and wine runtimes.

### Wine runtimes

Two egg variables pick the runtime with no image rebuild: `WINE_RUNTIME` chooses the family and `WINE_VERSION` the exact build.

| WINE\_RUNTIME | What it is | Bundled in image | WINE\_VERSION values | Release source and asset names |
| --- | --- | --- | --- | --- |
| wine | Upstream Wine | WineHQ devel 11.21 from the KYBER base image (/opt/wine-devel/bin/wine; no wine64) | bundled, latest, or a Kron4ek build: 11.23, 11.23-staging, 11.23-staging-tkg (add -wow64 for the WoW64 build) | Kron4ek/Wine-Builds, tag = the version number, `wine-<version>-amd64[-wow64].tar.xz` + `sha256sums.txt` (one file per release, covering every asset). |
| wine-ge | Lutris Wine-GE, KYBER's upstream choice | GE-Proton8-26 from the base image | bundled, or a tag such as GE-Proton8-25 | GloriousEggroll/wine-ge-custom, `wine-lutris-<tag>-x86_64.tar.xz` + `.sha512sum`. No builds newer than GE-Proton8-26 apart from -LoL ones. |
| proton | Valve Proton, as UMU-Proton | None | latest, or a tag such as UMU-Proton-11.0-2e | Open-Wine-Components/umu-proton (a fork of ValveSoftware/Proton released as tarballs; Valve ships Proton only through Steam), `<tag>-x86_64.tar.gz` + `.sha512sum` on newer releases, `<tag>.tar.gz` + `.sha512sum` on older ones (e.g. 10.0-4) |
| proton-ge (default) | GE-Proton | GE-Proton11-16 | bundled, latest, or a tag such as GE-Proton10-25 | GloriousEggroll/proton-ge-custom, `<tag>-x86_64.tar.gz` + `.sha512sum` on recent releases (e.g. 11-16), `<tag>.tar.gz` + `.sha512sum` on older ones (11-2 and earlier; 11-1 has both a plain x86\_64 asset and an -aarch64 one), so try the suffixed name first |
| proton-cachyos | CachyOS Proton | None | latest, or a tag such as cachyos-11.0-20261015-slr. CPU level from `WINE_CPU_LEVEL` (x86\_64 default, or x86\_64\_v3) | CachyOS/proton-cachyos, `proton-<tag>-<level>.tar.xz` + `.sha512sum`. Only the -slr tags carry binaries; -base tags hold source only. |

- **Version resolution:** an empty WINE\_VERSION means `bundled` where the image has a build, otherwise `latest`. `latest` runs `git ls-remote --tags` on the source repo, keeps only tags matching that runtime's release pattern (Kron4ek `^N.N(.N)?$`, Wine-GE and GE-Proton `^GE-ProtonN-N$`, UMU `^UMU-Proton-N.N-N…$`, CachyOS `^cachyos-…-slr$`), and takes the highest by `sort -V`. A blocklist isn't enough: old lowercase `proton-3.x` tags sort above `GE-Proton…`, and CachyOS also has -native, -nightly and experimental-\* tags. That avoids the rate-limited GitHub API. It resolves again on every boot, so a restart picks up new releases.
- **Downloads:** builds go to $HOME/.local/share/kyber/runtimes/\<runtime>/\<version>. The launcher checks sha512 wherever a checksum file exists. Kron4ek Wine has only HTTPS, so it logs a warning. Builds are extracted and cached, keeping the active and previous build per runtime (about 1 GB each for Proton builds).
- **Bundled builds:** the image bakes only GE-Proton (`ARG PROTON_GE_VERSION=GE-Proton11-16`, checked against its sha512) to /opt/runtimes/proton-ge/\<tag>. It keeps the base image's WineHQ devel and Wine-GE. ENV vars record each bundled path and version, so the launcher never hardcodes them.
- **Failures never block a start:** if resolving, downloading or checking a build fails, the launcher uses the cached copy, then that runtime's bundled build, then the bundled GE-Proton, each time with a clear warning. Bad values are rejected by the egg's validation rules.
- **How every runtime runs:** the launcher points MAXIMA\_WINE\_COMMAND at the build's Wine binary: `bin/wine64` or `bin/wine` for Wine builds, `files/bin/wine64` or `files/bin/wine` for Proton builds, preferring wine64 when it exists. Newer WoW64 builds may ship only `wine`. Maxima then takes its plain-Wine path, as upstream does with Wine-GE. Proton's own `proton` script and umu aren't used. MAXIMA\_DISABLE\_WINE\_VERIFICATION=1 stops Maxima from downloading its own Proton.
- **Why not umu-run (Maxima's native Proton path)?** umu always runs Proton inside the Steam Runtime container through pressure-vessel/bwrap. Its `UMU_NO_RUNTIME` variable is passed through but never used to skip that container. bwrap needs user namespaces, which Docker's default seccomp blocks in Pelican containers.
- **Compatibility caveat:** Proton builds (GE-Proton 11, UMU-Proton, CachyOS -slr) are built for the Steam Linux Runtime. Run directly on the Debian 13 base, some may miss host libraries, so check with `ldd` and add packages to the yolk as needed. WoW64 Wine builds need no i386 libraries.

### Launcher (/usr/local/bin/kyber-server)

1. Read every credential from its environment variable (see Credentials under Egg design): EA\_EMAIL, EA\_PASSWORD and KYBER\_TOKEN, plus KYBER\_SERVER\_NAME and `<GAME_FOLDER>/starwarsbattlefrontii.exe`. Build `--credentials` as EA\_EMAIL:EA\_PASSWORD; if an advanced user sets MAXIMA\_CREDENTIALS directly, it wins. If anything is missing or the password contains ':', fail with a message naming the variable and where to get it.
2. Pick the Wine runtime from WINE\_RUNTIME and WINE\_VERSION (see Wine runtimes). Resolve them to a build (bundled, cached, or downloaded and verified), log the runtime and version in use, and export MAXIMA\_WINE\_COMMAND.
3. Copy /opt/kyber/module/\* into $HOME/.local/share/kyber/module on every boot, so an image update refreshes the module. Copy vivoxsdk.dll into the game folder.
4. Wine prefix at $HOME/.local/share/maxima/wine/prefix: if system.reg is missing, run `wineboot --init` then `wineserver -w`. If the marker file `.kyber-wine-runtime` differs from the current runtime and version, run `wineboot -u`, so switching versions upgrades the prefix. Then write the marker. If the game fails, fall back to upstream's `winecfg` call.
5. Unset optional variables left empty in the panel. Build KYBER\_MAP\_ROTATION from maprotation.txt when the variable is empty. Set KYBER\_MOD\_FOLDER only when the mods folder holds exactly one .kbcollection.
6. Start the socat port relay (see Networking), then `exec /opt/kyber/kyber_cli [--debug] start_server --show-console --credentials=… --token … --game-path … --verbose [--startup-commands startup_commands.txt]`.

entrypoint.sh stays the standard Pelican one: cd to /home/container, export INTERNAL\_IP, expand {{VARS}} in STARTUP and eval it. Secrets never appear on the startup line.

## Egg design

The egg uses the PLCN\_v3 export format (the same shape as current pelican-eggs exports). Startup is the bare command `kyber-server`; everything else comes from variables.

- **Process management:** startup command `kyber-server`. Done string `Kyber started`. Stop `^C`, which tini forwards to the process group. Config files `{}`, logs `{}`.
- **Metadata:** tags kyber, battlefront, proton, wine. Features `pid_limit`. One docker image, "KYBER (Proton-GE)" → your registry image. Author and update\_url set by you.
- **Install script:** container = the yolk image itself (it ships kyber\_cli), entrypoint `bash`, working in /mnt/server. Create the game and mods folders. Skip the download if the exe exists, unless FORCE\_GAME\_DOWNLOAD=1. If EA\_TOKEN is empty, explain the SFTP upload option and exit 0. Otherwise run `kyber_cli download_game -p /mnt/server/<GAME_FOLDER> -t $EA_TOKEN` and check the exe exists afterwards. Pre-fetch the selected Wine runtime build when it isn't bundled, using the launcher's resolver, so the first boot is fast. Seed a commented maprotation.txt. Exit non-zero on failure.

### Credentials (environment variables)

Every credential is an egg variable, so Pelican injects it into the container as an environment variable. None go into files, image layers or the startup line.

| Credential | Env var | Used by | Where to get it |
| --- | --- | --- | --- |
| EA account email | EA\_EMAIL | Launcher: Maxima logs in to validate the game licence | Your EA login (the account must own Battlefront II) |
| EA account password | EA\_PASSWORD | Launcher | Same account; can't contain ':' because KYBER splits on it |
| KYBER token | KYBER\_TOKEN | Launcher: registers the server with KYBER's API | `kyber_cli get_token`, after logging in to KYBER at least once |
| EA token | EA\_TOKEN | Install script only: downloads the game | `kyber_cli get_ea_token` just before installing, because it expires quickly |

- The launcher builds `--credentials` as EA\_EMAIL:EA\_PASSWORD. MAXIMA\_CREDENTIALS stays as an optional advanced override and isn't shown in the panel.
- Pelican's own warning applies: no variable setting hides a value from the server's users, so anyone with access can read these. Use a dedicated EA account. As upstream does, the credentials also appear in kyber\_cli's process arguments inside the container.

### Variables

| Variable | Env | Default | Rules | User-editable |
| --- | --- | --- | --- | --- |
| Server Name | KYBER\_SERVER\_NAME | \[24/7\] KYBER Server | required, string, max:24 | yes |
| Server Description | KYBER\_SERVER\_DESCRIPTION | (empty) | nullable, string, max:256 | yes |
| Server Password | KYBER\_SERVER\_PASSWORD | (empty) | nullable, string, max:64 | yes |
| Max Players | KYBER\_SERVER\_MAX\_PLAYERS | 40 | required, integer, between:1,64 | yes |
| EA Email | EA\_EMAIL | (empty) | required, string, max:254 | yes |
| EA Password | EA\_PASSWORD | (empty) | required, string, regex: no ':' | yes |
| KYBER Token | KYBER\_TOKEN | (empty) | required, string | yes |
| EA Token (install only) | EA\_TOKEN | (empty) | nullable, string | yes |
| Map Rotation | KYBER\_MAP\_ROTATION | (empty) | nullable, string | yes |
| Mod Folder | MOD\_FOLDER | mods | required, regex: letters, digits, . \_ - | yes |
| Game Folder | GAME\_FOLDER | battlefront | required, same regex | no |
| Force Game Download | FORCE\_GAME\_DOWNLOAD | 0 | required, boolean | yes |
| Wine Runtime | WINE\_RUNTIME | proton-ge | required, in:wine,wine-ge,proton,proton-ge,proton-cachyos | yes |
| Wine Version | WINE\_VERSION | bundled | nullable, string, max:128, regex: bundled, latest, or a release tag or version (letters, digits, . \_ -) | yes |
| CPU Level (CachyOS only) | WINE\_CPU\_LEVEL | x86\_64 | required, in:x86\_64,x86\_64\_v3 | yes |
| Debug Logging | KYBER\_DEBUG | 0 | required, boolean | yes |

## Networking

Any port the panel allocates works. Players reach the server through KYBER's relay proxies, which the server connects out to.

- **Game port:** the module sets the Frostbite server port to 25200 (Module/Source/Core/Server.cpp) and there's no setting for it. The API also records 25200 as the host port (API/internal/rpc/server\_browser.go).
- **Why that doesn't matter:** the API returns `RequiresProxy: true` for every server. The Launcher then joins through a proxy (`type: PROXIED`, no port). The server keeps outbound WebSocket links to every proxy in KYBER's list, or to KYBER\_PINNED\_PROXY if set (Module/Source/Network/UDPSocket.cpp). So it needs outbound HTTPS/WSS, and no inbound port.
- **Direct connections:** for connect-by-IP (the console's join-by-IP path), the launcher runs `socat -T 600 UDP4-LISTEN:${SERVER_PORT},fork,reuseaddr UDP4:127.0.0.1:25200` when SERVER\_PORT isn't 25200. With 25200 it does nothing. Relayed clients show up to the game as 127.0.0.1, which matters only for IP-based bans on direct joins.
- **Several servers per node:** possible, because each container has its own 25200 internally. Confirm in testing that two servers on one node both register and accept players.
- **Unknown:** whether KYBER ever advertises a direct (non-proxied) address to clients. If it does, they would dial 25200 on the node's IP, not the allocation.

## Build plan

Six stages in order. Each ends with a check that has to pass before the next one starts. Stages 4 and 6 need your credentials and approval.

1. **Inspect upstream.** Pull the KYBER image (try registry.kyber.gg first, then the ghcr mirror) and check every path in the source table against the real image. Check: the paths are confirmed or the differences are written down, and the base image digest is recorded.
2. **Build the yolk.** Write the Dockerfile, entrypoint.sh and kyber-server, baking GE-Proton11-16 (sha512 checked) as the bundled default, plus the runtime resolver. Check the extracted layout under files/bin. Check: `docker build` succeeds, shellcheck is clean, and `docker run --rm --user 988:988 <img> bash -c '<proton wine> --version'` prints a Proton-GE version.
3. **Rehearse as Wings would, without credentials.** Run with `--user 988:988`, a bind-mounted /home/container owned by 988, `--tmpfs /tmp:size=100m`, STARTUP=kyber-server and SERVER\_PORT=27015/udp published. Check: a clear error for each missing input, the Wine prefix created as uid 988, the module copied, socat listening on 27015, and every WINE\_RUNTIME (wine, wine-ge, proton, proton-ge, proton-cachyos) resolves both latest and a pinned version, then downloads, verifies, caches and reaches the kyber\_cli launch. A bogus version falls back with a warning.
4. **Real game run (needs your credentials and approval).** Check free disk first (about 120 GB), then run the install script with a fresh EA\_TOKEN. Check: starwarsbattlefrontii.exe sits at the root of the game folder, the server logs `Kyber started` under Proton-GE, it appears in the KYBER browser, and a player can join. If Proton-GE fails, record the error, confirm wine-ge works, and report back before tuning. Then repeat the start on each other runtime and record which ones reach Kyber started.
5. **Generate the egg.** Build egg-kyber.json from install.sh with a script, not by hand-editing JSON. Check: the JSON parses, the variables match the table, and the image placeholders are replaced with your registry name.
6. **Ship (needs your approval).** Push the image and import the egg into Pelican. Check: you create a server on a non-25200 allocation, it installs, it reaches Running, and it shows in the browser.

## Risks and open questions

The biggest risk is that KYBER has only been proven on its bundled Wine-GE 8. Proton-GE 11 outside the Steam Runtime is untested with Battlefront II's injection and Denuvo flow, so the Wine-GE fallback ships too.

| Risk | Effect | Mitigation |
| --- | --- | --- |
| Proton builds misbehave outside the Steam Runtime (missing libs, the new WoW64 layout, injection or licensing failures) | Server never reaches Kyber started | Wine-GE and WineHQ stay one variable away; check missing libraries with ldd and add packages; try an older version |
| Runtime download at boot fails (GitHub unreachable, typo in a tag, a release with no Linux binaries such as CachyOS -base) | Boot delayed or on a different runtime than chosen | Fallback chain (cache, then bundled, then GE-Proton) with a loud warning; `latest` filters out source-only tags; the install script pre-fetches |
| Kron4ek Wine builds have no checksum file | A tampered download goes unnoticed | HTTPS only, with a warning; optionally pin SHA256s from the release notes later |
| Cached runtimes fill the disk | About 1 GB per Proton build | Keep only the active and previous build per runtime |
| Upstream image paths change | Build or launcher breaks | Stage 1 checks paths; pin the base by digest in the README; fail the build loudly if an expected file is missing |
| Wings PID limit (default 512 tasks) | Wine and game threads hit the limit and the process dies | `pid_limit` feature; README tells admins to raise docker.container\_pid\_limit |
| EA token expires before install | Download fails | The install script says to generate a fresh token and reinstall |
| Small /tmp tmpfs (100 MB by default in Wings) | Wine or runtime extraction fails | Extract runtimes under $HOME, not /tmp; confirm in stage 3 |
| Secrets are visible in the panel | Subusers can read the EA password | Document it; recommend a dedicated EA account that owns the game |

- [ ] For each runtime, is the binary wine64 or only wine, and which ones actually run Battlefront II under KYBER? *Layout answered in Stage 1 findings; running BF2 is for production testing.*
- [ ] Does the game need upstream's `winecfg` call, or is `wineboot` enough?
- [x] Does kyber\_cli accept `--debug` before the subcommand and `--verbose` after it? *Yes: both are global flags and parse before or after `start_server`.*
- [ ] Do two KYBER servers on one node both register and accept players?
- [x] Which registry and image name should the yolk be pushed to, and what goes in the egg's author field? *ghcr.io/stealthx3/kyber-yolk; author 6005279+Stealthx3@users.noreply.github.com.*

## Stage 1 findings (2026-12-03)

Checked against the real image (ghcr `latest`, digest sha256:eb457ca10542dd44e56ab78f7966c9ef37d08080e02640b8f6ee8e3ceb6ddb94) and real release assets. Each runtime was downloaded, checksum-verified and run with `--version` inside the KYBER base image.

| Runtime | Build | Checksum | Wine binary | `--version` |
| --- | --- | --- | --- | --- |
| wine | Kron4ek 11.23 amd64 / 11.23 staging-tkg wow64 / 11.21 amd64 | sha256 OK | bin/wine only (no wine64, even non-WoW64) | wine-11.23 / 11.23 TkG Staging NTsync / 11.21 |
| wine-ge | GE-Proton8-26 / 8-25 | sha512 OK | bin/wine64 | wine-8.0-3001 / 8.0-2786 (Staging) |
| proton | UMU-Proton-11.0-2e / 10.0-4 | sha512 OK | files/bin/wine only / files/bin/wine64 | wine-11.0 / wine-10.0 |
| proton-ge | GE-Proton11-16 / 10-25 | sha512 OK | files/bin/wine only / files/bin/wine64 | wine-11.0 / wine-10.0 (Staging) |
| proton-cachyos | cachyos-11.0-20261015-slr / 20261014-slr | sha512 OK | files/bin/wine only | wine-11.0 (CachyOS) |

- Rule confirmed: use wine64 when present, else wine. Every Wine 11 build ships only `wine`.
- Image facts: Debian 13.7; runs as root; WORKDIR /opt/kyber; exposes 25200/**tcp**; already sets MAXIMA\_DISABLE\_WINE\_VERIFICATION=1, MAXIMA\_DISABLE\_QRC=1 and MAXIMA\_WINE\_COMMAND=/home/kyber/wine/bin/wine64. i386 multiarch is enabled. No tini, socat, curl, git or iproute2. /opt/kyber and the module paths match the source table.
- Upstream entrypoint appends `--debug` when MAXIMA\_LOG\_LEVEL=debug, and runs `winecfg` on every start.
- kyber\_cli also has `--skip-updates` (global) and `--module-path` (start\_server). `--credentials` is documented as `<persona:password>`; whether an email works is untested.
- Missing shared libraries (ldd, inside the base image) are all for optional Wine DLLs: FFmpeg (Proton's own media path; GE-Proton 11 wants libavcodec.so.62, which Debian 13 doesn't ship), libpcap, libcapi20, GStreamer GL, OpenXR, libpiper, PipeWire. The yolk installs the Debian ones that exist; none should matter for a headless server.
- Only two CachyOS -slr releases exist (20261014, 20261015); -native and -base tags have no release; -nightly releases are prereleases with other asset names.
- Owner decision: no VM lab and no local rehearsal. Stages 2 to 4 are tested in production by the owner, so the stage 3 checks above are now the owner's test list.

## Claude Code handoff prompt

Export this doc as Markdown, save it as PLAN.md in an empty working folder (add the draft kyber-pelican folder too if you want it as a reference), then paste the prompt below into Claude Code from that folder.

```text
Build a Pelican Panel egg and yolk for a KYBER (Star Wars Battlefront II 2017) dedicated server. PLAN.md in this folder is the spec: read all of it before writing any code. It records what KYBER's source code actually does (often different from KYBER's docs), the yolk and egg design, the credentials, the Wine runtime matrix, the networking model, a 6-stage build plan with a check for each stage, and the risks and open questions. If ./kyber-pelican exists, it is an untested earlier draft: reuse what's useful, but PLAN.md wins where they differ.

Key points (details in PLAN.md):
- Yolk = a thin layer on KYBER's official image (registry.kyber.gg/kyber-server:latest, mirror ghcr.io/armchairdevelopers/kyber-server:latest), adapted to Pelican: user 'container', HOME=/home/container, tini, standard STARTUP entrypoint, module copied out of /root so uid 988 can read it.
- Wine runtime is chosen by env vars, no rebuild needed: WINE_RUNTIME = wine | wine-ge | proton | proton-ge (default) | proton-cachyos, and WINE_VERSION = bundled | latest | a specific tag or version (WINE_CPU_LEVEL for CachyOS). The image bakes GE-Proton11-16 (sha512 checked) and keeps the base image's WineHQ devel and Wine-GE. Everything else is resolved with git ls-remote, downloaded from the release sources in PLAN.md, verified, and cached under $HOME. Failures fall back to cache, then bundled, then GE-Proton, with a warning. Every runtime runs by pointing MAXIMA_WINE_COMMAND at its Wine binary, with MAXIMA_DISABLE_WINE_VERIFICATION=1. Don't use umu-run: its Steam Runtime container needs user namespaces, which Pelican containers don't allow.
- Credentials are egg variables, so Pelican passes them as env vars: EA_EMAIL, EA_PASSWORD (no ':'), KYBER_TOKEN, and EA_TOKEN (install only). The launcher builds --credentials from EA_EMAIL:EA_PASSWORD; MAXIMA_CREDENTIALS is an optional advanced override. Secrets never go on the startup line.
- Ports: KYBER hardcodes 25200 internally but every server is proxied (RequiresProxy=true), so any panel allocation works. Relay SERVER_PORT/udp to 25200 with socat for direct connects.

How to work:
- Follow the build plan's stages in order and don't start a stage until the previous one's check passes. Keep a short progress log in PROGRESS.md.
- Before writing code, check every upstream fact PLAN.md relies on against the real image and real release assets, especially each runtime's asset names and its wine vs wine64 layout. Fix the plan when reality differs, and tell me.
- Rehearse the way Wings runs servers: --user 988:988, a bind-mounted /home/container owned by 988, --tmpfs /tmp:size=100m, STARTUP=kyber-server, a non-25200 SERVER_PORT. Exercise every WINE_RUNTIME with both latest and a pinned version.
- Generate egg-kyber.json (PLCN_v3) with a script from install.sh and a variables definition. Don't hand-edit the JSON.
- shellcheck every script. Validate the JSON.

Stop and ask me before: any game download (about 100 GB; check free disk space first), running with real credentials, pushing an image, committing to git, or importing into Pelican. Ask me for the registry image name and the egg author. Never write my EA email, password or tokens into files, image layers, logs you save, or git; read them from env vars I set in the shell.

When you finish (or get blocked), report: what you verified for real vs. what is still assumed, every difference from PLAN.md, which runtimes reached "Kyber started", the answers to PLAN.md's open questions, and the final file list: yolk/Dockerfile, yolk/entrypoint.sh, yolk/kyber-server, install.sh, egg-kyber.json, README.md.
```

## Sources

- [KYBER source](https://github.com/ArmchairDevelopers/Kyber): CLI/docker/Dockerfile and entrypoint.sh, CLI/lib/commands/start\_server\_command.dart and download\_game.dart, CLI/lib/command\_runner.dart, Module/Source/Core/Server.cpp and Client.cpp, Module/Source/Network/UDPSocket.cpp, API/internal/rpc/server\_browser.go, .github/workflows/deploy-cli.yaml
- [Maxima source](https://github.com/ArmchairDevelopers/Maxima): maxima-lib/src/util/native.rs, unix/wine.rs, core/launch.rs
- [umu-launcher source](https://github.com/Open-Wine-Components/umu-launcher): umu/umu\_run.py (UMU\_NO\_RUNTIME handling)
- [flutter\_rust\_bridge v2.11.1](https://github.com/fzyzcjy/flutter_rust_bridge): frb\_dart/lib/src/loader/\_io.dart
- [GE-Proton releases](https://github.com/GloriousEggroll/proton-ge-custom/releases)
- [KYBER: Prerequisites](https://feedback.kyber.gg/help/articles/5882652-prerequisites)
- [KYBER: Setting up a server on Linux](https://feedback.kyber.gg/help/articles/7285572-setting-up-a-server-on-linux)
- [KYBER: Configuring and running your server](https://feedback.kyber.gg/help/articles/4977303-configuring-and-run-your-server)
- [Pelican: Creating a custom egg](https://pelican.dev/docs/eggs/creating-a-custom-egg)
- [Pelican: Creating a custom yolk](https://pelican.dev/docs/eggs/creating-a-custom-yolk)
- [pelican-eggs/yolks](https://github.com/pelican-eggs/yolks) and [pelican-eggs/games-steamcmd](https://github.com/pelican-eggs/games-steamcmd): reference Dockerfile, entrypoint and PLCN\_v3 egg format

* [Kron4ek/Wine-Builds releases](https://github.com/Kron4ek/Wine-Builds/releases) (asset names checked on [11.23](https://github.com/Kron4ek/Wine-Builds/releases/tag/11.23))
* [GloriousEggroll/wine-ge-custom](https://github.com/GloriousEggroll/wine-ge-custom)
* [Open-Wine-Components/umu-proton releases](https://github.com/Open-Wine-Components/umu-proton/releases)
* [CachyOS/proton-cachyos releases](https://github.com/CachyOS/proton-cachyos/releases) (asset names checked on [cachyos-11.0-20261015-slr](https://github.com/CachyOS/proton-cachyos/releases/tag/cachyos-11.0-20261015-slr))

## Progress checklist

Tracks the build plan above for the progress page (`node scripts/progress.mjs`). Phase 0 is project setup; phases 1 to 6 are the build plan's stages.

### Phase 0 — Project setup
- [x] **0.1** Adopt the repo, PII, progress and phone-alert standards
- [x] **0.2** Lab VM set up, then dropped by the owner (testing moves to production)

### Phase 1 — Inspect upstream
- [x] **1.1** Pull the KYBER server image and record its digest
- [x] **1.2** Check every path in the source table against the real image
- [x] **1.3** Check each runtime's release tags, asset names and checksum files
- [x] **1.4** Check each runtime's wine vs wine64 layout and library needs
- [x] **1.5** Write every difference back into this plan

### Phase 2 — Write the yolk
- [x] **2.1** Write the Dockerfile, baking GE-Proton11-16 with its sha512 checked
- [x] **2.2** Write entrypoint.sh (standard Pelican entrypoint)
- [x] **2.3** Write the kyber-server launcher with the runtime resolver
- [x] **2.4** shellcheck is clean on every script

### Phase 3 — Generate the egg
- [x] **3.1** Write install.sh
- [x] **3.2** Script builds egg-kyber.json from install.sh and a variables definition
- [x] **3.3** JSON parses, its variables match the table, image and author filled in
- [x] **3.4** README covers build, import, variables, runtimes and limits

### Phase 4 — Production testing (owner)
- [x] **4.1** `docker build` succeeds and GE-Proton prints its version as uid 988
- [ ] **4.2** Missing inputs give clear errors; prefix, module and port relay work
- [ ] **4.3** Every runtime resolves `latest` and a pinned version, or falls back with a warning
- [ ] **4.4** Game installs and the server logs `Kyber started` under Proton-GE
- [ ] **4.5** Server shows in the KYBER browser and a player can join
- [ ] **4.6** Record which other runtimes reach `Kyber started`

### Phase 5 — Ship (owner approval)
- [x] **5.1** Push the image to ghcr.io/stealthx3/kyber-yolk
- [ ] **5.2** Import the egg into Pelican
- [ ] **5.3** Copy the yolk to th-yolks and the egg to th-pelican
