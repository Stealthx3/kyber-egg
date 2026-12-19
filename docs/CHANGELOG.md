# Changelog

All notable changes to this project are documented here. Format: [Keep a Changelog](https://keepachangelog.com/en/1.1.0/); versions follow [SemVer](https://semver.org/).

## [Unreleased]

### Fixed (EA's December 2026 game update; tested with a stand-in for kyber_cli, not yet with a real EA login)
- The server no longer started after EA's update of Battlefront II and KYBER 2.0.0-beta10.3. KYBER now runs its own build of the game's executable, `kyber_starwarsbattlefrontii.exe`, and needs current game files; the yolk still carried the older KYBER and started the stock exe. The launcher installs that executable with `kyber_cli patch_game`, starts it, and replaces it when a KYBER release asks for another build.
- A reinstall now really repairs and updates the game: it checks every file against the CRC-32 in EA's download index, deletes the wrong ones and downloads exactly those, and checks again afterwards. Maxima itself only compares file sizes, so damaged or changed files of the same size were kept. Files that left the game are removed from `Data` and `Patch`. If the index can't be read, the installer falls back to file sizes and says so.
- Force Game Download = 1 deletes all game files and the Wine prefix first (before, it changed nothing for files already there).
- A reinstall without an EA login left an existing game untouched but reported success. It now fails with `NOT REINSTALLED`.
- **Install hung at 100% without any change in the console.** When a connection to EA goes silent without closing, kyber_cli waits forever, and it can show 100% because it counts a dropped connection's bytes twice. The installer now watches what really arrives, says `WAITING: no data from EA for ...`, ends the pass after 90 seconds and downloads only the unfinished files again. The download of KYBER's game executable has the same protection and shows its progress. Reproduced and tested in the VM lab with the real kyber_cli under Pelican's Wings.
- An install could be killed for lack of memory: Wings limits install containers to about 1 GB, and data waiting to be written counts, so a connection faster than the disk filled it. The installer now pauses the download briefly until the disk has caught up, and continues after such a kill instead of failing.
- Some of kyber_cli's messages (dropped connections, the game's setup program, the game build) were swallowed together with its progress line.
- A download with failed files no longer counts as finished, and the server refuses to start on half-updated files.
- A dropped connection during the game download ("Downloader error ... IncompleteBody") left a damaged file, and the install then hung near 100%. Maxima retries by appending to the half-written file and still reports success. The installer now repeats the download until a pass has nothing left to fetch, fetching only the affected files again, and ends kyber_cli when it no longer exits by itself.
- After a failed install the files stayed owned by root, so a server that worked before could no longer start.
- Wine's `XDG_RUNTIME_DIR is invalid or not set` message is gone (it was harmless).

### Added
- The installer shows its four steps as headings, and verification has its own progress lines: checked and total size, speed, percentage, files, damaged files and time left.
- One EA Token is enough: the launcher turns it into a saved EA login that renews itself.
- `tools/build-yolk.sh` and a workflow that rebuilds the image when KYBER releases a new server image. The build stops if KYBER changes how its server is started.
- Console warnings when the image is older than KYBER's, and when KYBER rejects the server's game version.
- Wine thread sync (`WINE_SYNC`, default `auto`): the launcher turns on fsync for builds that have it (GE-Proton, Wine-GE), as Proton's own script does, instead of Wine's server-side synchronization, which can make server ticks uneven (a likely cause of in-game connection warnings while play is smooth). `esync` and `server` can be chosen; the console shows the mode next to the runtime.
- Tick statistics (`KYBER_TICK_STATS=1`): a small KYBER plugin shipped in the image logs the server's ticks per second and average and worst tick time every 10 seconds.
- Console commands: lines typed in the panel console now run in the game console (KYBER's `kyber_interface.Common/RunCommand` gRPC call, sent with curl). `help` lists some KYBER commands. kyber_cli itself doesn't read the console, so commands did nothing before. Each delivered command is confirmed with `[kyber] Sent to the game console: ...`, since KYBER prints a result only when the command returns text.
- Clean stop: the panel's Stop (or typing `stop`) broadcasts a warning, asks the game to close, waits for kyber_cli, ends the Wine session with SIGTERM if needed (wineserver saves the registry), stops the port relay and exits 0. Before, `tini -g` sent SIGINT to every process at once. `tini` now signals only the launcher, which `entrypoint.sh` starts with `exec`.

### Security
- The server console and Docker's log showed the EA email and password in plain text: `kyber_cli --verbose` prints all its arguments. `--verbose` is now passed only with `KYBER_DEBUG=1`, and all server output passes a filter that replaces the EA login, password, email and KYBER token with `[hidden]`.

### Fixed (tested in the VM lab under real Wings)
- A reinstall hung for good at "kyber_cli: 100.00%". The game's installer steps ("touchup") failed with `wine: '.../maxima/wine/prefix' is not owned by you`, because the previous install had handed the prefix to the server user and the installer runs as root, and kyber_cli kept running after its "Error when downloading!". The installer now takes the prefix back for the run, and stops kyber_cli 15 seconds after that error and fails the install with it.
- The touchup then failed with "Application tried to create a window, but no driver could be loaded". The installer now gives Wine a virtual display (Xvfb, already in the image) and a runtime directory.
- With the game files present but the touchup not done, a reinstall skipped the download, so the touchup never ran. The installer now resumes a download that Maxima still lists as unfinished (it takes seconds once the files are there).
- The game crashed while Kyber was injected (page fault in msvcp140). The touchup installs Microsoft's VC++ 2015 runtime, whose msvcp140 is too old for Kyber.dll; the prefix now prefers Wine's own msvcp140 and vcruntime140. The launcher also copies GE-Proton's vkd3d DLLs into the prefix and sets `WINEDLLPATH` as Proton's own script does, so d3d11 loads.

### Changed
- The download's time-left estimate works in hundredths of a percent, so it no longer jumps at each whole percent.
- The install console prints a new progress line every 5 seconds during the game download: time elapsed, data on disk, speed, kyber_cli's own percentage and an estimate of the time left. kyber_cli's other messages still appear, without its redrawn progress line.
- The installer now prepares the Wine runtime and Maxima's Wine prefix before the download, so the first boot doesn't have to. `kyber-server --with-wine [CMD]` does this and then runs CMD.

### Fixed
- The game download failed at the end with "Error when downloading!" after `wine: chdir to /home/container/.local/share/maxima/wine/prefix : No such file or directory`. After the files arrive, Maxima runs the game's installer steps ("touchup") in Wine, and the install container had neither a Wine prefix nor a /home/container. The installer now points /home/container at the server folder, creates the prefix and runs the download with the server's Wine settings.

### Fixed
- Install failed at once with "bash: /mnt/install/install.sh: Permission denied" and no other output: Wings runs the install container as the image's user, which could not read the root-only install mount. The egg now installs with the new `:installer` tag (same layers, root), and the script hands its files to the server folder's owner.
- The `:latest` tag now also defaults to root, so an egg whose install container is still `:latest` (not re-imported) installs too. Server containers are unaffected: Wings always starts them with its own user.

### Added

- Project structure per REPO-STRUCTURE-STANDARD.
- Yolk (`yolk/Dockerfile`, `yolk/entrypoint.sh`, `yolk/kyber-server`) on KYBER's ghcr image with GE-Proton11-16 bundled and a runtime resolver for wine, wine-ge, proton, proton-ge and proton-cachyos.
- `install.sh` and `egg-kyber.json` (PLCN_v3), generated by `tools/build-egg.py` from `tools/egg-variables.json`.
- `tools/inspect-runtimes.sh`: stage 1 check of every runtime's assets, checksums and layout.
