# Lab — kyber
_Standard: VM-LAB-STANDARD v1.3 · Created 2026-12-03_

## Host (from lab.sh doctor)
- libvirt with virt-install 5.1.0, virt-manager: yes, KVM: yes, LXC driver: yes
- Network: default (NAT) · Pool: VMDisks
- Host: 16 CPUs, 125 GB RAM

## Guest decision (§2)
| Role | Kind | Rule | "Yes" answers | Note |
|---|---|---|---|---|
| main | vm | 2 | Q2, Q3, Q7 | runs Docker, Wings as a systemd service and the Pelican panel; reinstall tests need snapshots |

## Guests (watch in virt-manager → QEMU/KVM)
| Guest | Kind | Base | vCPU/RAM | Purpose | Snapshots |
|---|---|---|---|---|---|
| lab-kyber-main | vm | lab-base-debian13 | 8 / 16 GB, 220 GB disk | Pelican panel + Wings + a KYBER test server, game installed by the egg | clean |
| lab-kyber-wings | vm | lab-base-debian13 | 8 / 16 GB, 220 GB disk | Pelican panel + Wings; installs against a local stand-in for EA, no real credentials | clean |

## Provisioning
- `scripts/provision.sh`: Docker (docker.io, docker-cli, docker-compose), Pelican Wings (pinned, checksum-verified) as a systemd service, the Pelican panel in Docker (`ghcr.io/pelican/panel`, SQLite).
- `scripts/lab-pelican.sh`: first panel setup, a lab-only admin user (random password in the guest's `~/pelican-admin.txt`), node `kyber-lab`, Wings config, egg import from the synced `egg-kyber.json` (same UUID, updates in place), allocation 27015 (not 25200, to exercise the relay) and the server "KYBER lab". Re-running re-imports the egg.
- `scripts/lab-tunnel.sh` (workstation): forwards the panel to http://localhost:8081. The panel's APP_URL is that address; Wings allows it as a websocket origin and reaches the panel at the guest's own IP.
- The owner types EA Email, EA Password, KYBER Token and EA Token into the server's Startup tab. They never pass through Claude, and nothing here copies them out of the guest.

## Commands
- Build/sync: `scripts/lab.sh run 'bash scripts/lab-pelican.sh'`
- Install log (script output only, never the environment block, which holds the secrets): `sudo sed -n '/Script Output/,$p' /var/log/pelican/install/<uuid>.log`
- Watch: `scripts/lab.sh view`

## Host exceptions
- none

## Log
- 2026-12-03 — VMDisks had 103 GiB free; the owner approved deleting lab-icefin-qa3, lab-icefin-qa2, lab-wcr-clone-main and lab-icefin-htpcsim (264.7 GiB free after). lab-kyber-main created and provisioned; Wings v1.0.0-rc.4, panel image ghcr.io/pelican/panel:latest (the pelican-dev path is not published).
- 2026-12-03 — First install without an EA token passed under real Wings. Full install with the game download started (about 27 MiB/s).
- 2026-12-03 — Full install reached 100% then hung (prefix owned by uid 988 from the earlier install; kyber_cli does not exit on error). Fixed in install.sh (chown, error stop, Xvfb, resume). Server crashed in msvcp140 after the touchup; fixed in kyber-server (builtin override, vkd3d DLLs). Server test images built in the guest as `ghcr.io/stealthx3/kyber-yolk:lab` (not on ghcr, so Wings uses the local image). `Kyber started`, panel shows Running.
- 2026-12-18 — lab-kyber-wings created (role `wings`); lab-kyber-main is still defined, but its disk is gone from VMDisks. Wings would not start because the panel's Docker network had taken the range Wings uses; fixed in provision.sh. The installs ran the real kyber_cli against a local stand-in for EA's login, catalog and download service that serves the owner's own copy of the game (90 GiB) and can drop or silence connections. Only the lab copy of KYBER's library trusts its certificate.
