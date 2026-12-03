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
