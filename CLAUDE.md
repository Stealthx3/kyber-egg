# KYBER Pelican egg + yolk

This folder builds a Pelican Panel egg and Docker yolk for a KYBER (Star Wars Battlefront II 2017) dedicated server.

## Read first
- `docs/PLAN.md` is the spec: the upstream findings, the design, the build stages with their checks, the risks and open questions. Read all of it before writing any code.
- `docs/PROMPT.md` is the task brief that starts the work.
- `kyber-pelican/` is an untested earlier draft (from before the Wine-runtime and credential changes). Reuse what helps; `docs/PLAN.md` wins where they differ. Don't edit it, and leave it out of the final output.

## Target layout
```
yolk/Dockerfile
yolk/entrypoint.sh
yolk/kyber-server        # launcher
install.sh               # egg install script (source of truth)
tools/build-egg.*        # generates egg-kyber.json from install.sh + a variables definition
egg-kyber.json           # generated, PLCN_v3; never hand-edited
README.md
docs/PLAN.md             # the spec, with the progress checklist at its end
docs/PROMPT.md           # the task brief
docs/PROGRESS.md         # short running log: stage, what was checked, what changed vs PLAN.md
```

## Rules
- Work through docs/PLAN.md's build stages in order. Don't start a stage until the previous stage's check passes, and log each one in docs/PROGRESS.md.
- Check upstream facts against the real KYBER image and the real release assets before relying on them. When reality differs from docs/PLAN.md, update it and say so.
- Rehearse the way Wings runs a server: `--user 988:988`, a bind-mounted /home/container owned by 988, `--tmpfs /tmp:size=100m`, `STARTUP=kyber-server`, and a SERVER_PORT other than 25200. Put the test volume in `./test-server/` (gitignored).
- Run shellcheck on every script and validate the egg JSON after each change.

## Credentials
- They come only from environment variables: EA_EMAIL, EA_PASSWORD, KYBER_TOKEN, and EA_TOKEN (install only). See `.env.example`. The user exports them in the shell, or keeps them in an untracked `.env`.
- Never write their values into files, image layers, the egg, logs you save, docs/PROGRESS.md or git. Pass them to test containers with `-e VAR` (the name only, so the value comes from the shell).

## Ask before
- Any Battlefront II download (about 100 GB; check free disk space first).
- Any run that uses real credentials.
- Pushing an image, committing to git, or importing into Pelican.
- Choosing the registry image name or the egg's author: ask, don't guess.

## Standards
These ai-assets standards apply to this project (copies in `docs/standards/`):
- `VM-LAB-STANDARD.md`: Build/test only via scripts/lab.sh (see docs/LAB.md). Guests are watchable in virt-manager. The lab runs a real Pelican panel and Wings (owner asked for VM testing on 2026-12-03).
- `REPO-STRUCTURE-STANDARD.md`: layout, README, decision log (`docs/DECISIONS.md`); check with `node scripts/repo-check.mjs check`.
- `PII-REDACTION-STANDARD.md`: no personal or environment details anywhere; public identity Stealthx3. Scan with `node scripts/pii-scan.mjs scan` before anything leaves the machine.
- `PROGRESS-BAR-STANDARD.md`: progress page generated from the checklist at the end of `docs/PLAN.md` by `node scripts/progress.mjs`.
- `PHONE-ALERTS-STANDARD.md`: Phone alerts: see PHONE-ALERTS-STANDARD; hooks installed, check with node scripts/phone-alerts.mjs check.
