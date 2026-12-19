# Decision & action log

User decisions and actions on this project, oldest first. Maintained by Claude per REPO-STRUCTURE-STANDARD;
add entries with `node scripts/repo-check.mjs log <kind> "<text>" --why "<reason>"`.

- **2026-12-03** · action · Adopted REPO-STRUCTURE-STANDARD v1 — _why:_ standard included in the project
- **2026-12-03** · action · Supplied five ai-assets standards (repo structure, PII redaction, VM lab, progress bar, phone alerts) for this project — _why:_ standards attached to the task
- **2026-12-03** · decision · Egg author is the public Stealthx3 no-reply identity; yolk image is ghcr.io/stealthx3/kyber-yolk
- **2026-12-03** · decision · Finished yolk goes to th-yolks and the egg to th-pelican (Tesseract-Hosting Gitea repos) — _why:_ chosen when asked where the yolk and egg should live
- **2026-12-03** · decision · Skip the VM lab for this project; testing happens in production, done by the owner — _why:_ owner's call
- **2026-12-03** · action · Destroyed the project's lab VM (lab-kyber-egg-main) and its overlay disk — _why:_ VM lab skipped for this project
- **2026-12-03** · approval · Deleted the duplicate plan export (KYBER Pelican Egg & Yolk Build Plan.md) — _why:_ identical to PLAN.md apart from a personal byline
- **2026-12-03** · decision · Moved PLAN.md, PROMPT.md and PROGRESS.md into docs/ — _why:_ repo structure standard
- **2026-12-03** · decision · License the project under MIT
- **2026-12-03** · decision · Copy the yolk to th-yolks and the egg to th-pelican only after production tests pass
- **2026-12-03** · action · Made the progress page publicly readable by link
- **2026-12-03** · action · Created the public repository Stealthx3/kyber-egg and pushed the yolk to ghcr.io/stealthx3/kyber-yolk — _why:_ owner asked to publish the yolk and the project
- **2026-12-03** · decision · Install with a root :installer tag of the yolk instead of a separate installer image — _why:_ Wings runs the installer as the image user and /mnt/install is root-only; a second build target reuses every layer, so nodes pull nothing extra
- **2026-12-03** · decision · Run the game download through kyber-server --with-wine, with /home/container linked to /mnt/server in the installer — _why:_ Maxima's post-download touchup runs in Wine from the server's prefix; matching paths keep the prefix valid at runtime
- **2026-12-03** · action · Resumed testing in a VM lab (lab-kyber-main: Pelican panel in Docker plus Wings v1.0.0-rc.4) — _why:_ owner asked to test in a VM until the egg works; production was still failing
- **2026-12-03** · approval · Deleted four unused lab VM disks (lab-icefin-qa3, lab-icefin-qa2, lab-wcr-clone-main, lab-icefin-htpcsim) for space — _why:_ the game download needs about 100 GB in the guest
- **2026-12-03** · decision · Server output passes a filter that hides the EA login and KYBER token; kyber_cli runs with --verbose only when KYBER_DEBUG=1 — _why:_ --verbose printed the EA email and password in plain text to the panel console and Docker's log
- **2026-12-03** · decision · The prefix prefers Wine's own msvcp140 and vcruntime140 — _why:_ the game's installer steps install the VC++ 2015 runtime, and Kyber.dll crashes in that old msvcp140
- **2026-12-03** · decision · Console commands go to KYBER's RunCommand gRPC call; the panel's Stop runs an ordered shutdown in the launcher, with tini signalling only the launcher — _why:_ kyber_cli ignores the console, and tini -g killed every process at once on Stop
- **2026-12-03** · decision · Default Wine thread sync to fsync (WINE_SYNC=auto) and add a TickStats plugin (KYBER_TICK_STATS) to measure server ticks — _why:_ Wine started directly uses server-side sync, a likely cause of in-game connection warnings while play is smooth
- **2026-12-18** · decision · EA login for patch_game comes from one EA token, kept as Maxima's saved login — _why:_ patch_game can't use the email and password, and EA tokens expire
- **2026-12-18** · decision · Reinstall updates the game and removes every file but the .cas archives first — _why:_ Maxima compares only file sizes, so changed files of the same size would be kept
- **2026-12-18** · decision · Rebuild the yolk by a scheduled workflow; the build stops when KYBER's entrypoint changes — _why:_ owner asked for a lasting fix; the December 2026 update changed the start procedure unnoticed
- **2026-12-18** · approval · Publish the update for EA's December 2026 game update: push to main, replace the :latest and :installer images — _why:_ the published version can't start a server since that update; real-game test follows on the owner's server
- **2026-12-18** · decision · A reinstall checks every game file against the CRC-32 in EA's zip index instead of trusting file sizes — _why:_ a damaged archive of the right size survived a reinstall
