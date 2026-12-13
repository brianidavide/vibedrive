# Changelog

Versions are dates: `YYYY.MM.DD.N` (N counts the releases of that day). The number lives in
[`VERSION`](VERSION); the launcher compares it with the one on GitHub and offers to update the
launcher and scripts on the disk when it is higher. Each version is also a git tag (`v2026.12.01.1`)
and a GitHub release, created automatically when `VERSION` changes on `main`.

The container image is versioned separately: it is rebuilt every week and tagged with its build date
on GHCR (`ghcr.io/brianidavide/vibedrive:YYYYMMDD`, plus `:latest`).

## 2026.12.13.3

- **Selecting CLIs uses TAB**: in Install / remove, the list said to press SPACE to select an item, but the
  `gum` in the image (2.x) ignores SPACE there, so nothing happened (for example when trying to add Lumo
  CLI). The help line now names the keys that work: TAB or X select/unselect, ENTER confirms.

## 2026.12.13.2

- **Menus already open pick up updates**: a menu read the list of CLIs only when it started, so after the
  launcher updated the disk, windows opened earlier still showed the old list (Lumo CLI was missing from
  Install / remove). The menu now notices: a new catalog is reloaded on the spot, and a new menu restarts
  itself on the new version, in the same project and the same window. Menus started before this version
  still need to be closed and reopened once.
- **Extra tools are clearly optional**: after the AI assistants, Install / remove no longer opens a second
  list that looked like a request to install wrangler. It asks first whether you want an extra tool (the
  answer is No unless you change it), and shows the list straight away only if one is already installed,
  so it can be removed.

## 2026.12.13.1

- **Lumo CLI in the catalog**: [lumo-cli](https://github.com/brianidavide/lumo-cli), an unofficial terminal
  agent for Proton Lumo that runs on a Lumo plan, can now be chosen in ⚙ Maintenance → Install / remove
  like the other AI CLIs, and is updated daily with them. Its login stays in `~/.config/lumo-cli` on the disk.

## 2026.12.07.1

- **Reasonance in the menu**: the image now includes [Reasonance](https://github.com/RSNNC/reasonance-build)
  (AUR `reasonance-bin`), a window with chat, preview and voice over the same AI CLIs on the disk. The menu
  offers it first; every CLI is still there in the terminal, and the menu puts first whatever was opened
  last. `vibedrive reasonance` starts it directly. The image smoke test checks that it is there, that
  every library it needs is found, and that its licence and NOTICE are in place.

## 2026.12.05.1

- **Closing one vibedrive window no longer kills the sessions in the others**: the first window's menu
  was the container's main process, so closing that window (or leaving its menu) stopped the container
  and every AI CLI running in any other window, even mid-answer. The container now runs in the
  background and every window is an equal session: closing a window ends only its own session, and the
  container stops when the last one closes. Image rollback/removal from the menu now waits until the
  other windows are closed.

## 2026.12.03.2

- **The higher process limit also reaches a vibedrive that is already open**: opening another window
  joins the running container, so one started before 2026.12.03.1 kept the old 2048 cap (and kept
  crashing CLIs) for as long as any window stayed open. The launcher now raises it in place with
  `podman update`, without stopping the sessions already running.

## 2026.12.03.1

- **AI CLIs no longer crash at random under load**: podman limits a container to 2048 processes and
  threads by default. A browser driven by an agent (about 20 threads per open tab) plus a few AI CLIs
  reached it, and from then on every new thread or process failed (`fork: retry: Resource temporarily
  unavailable`), crashing whichever CLI tried. The limit is now 32768.

## 2026.12.01.1

- **Window title shows the project**: `<project> — vibedrive` in the menu, `<project> · <CLI> — vibedrive`
  while a CLI runs. Konsole only shows program-set titles with tab title format `%w`, so the launcher
  switches the current tab to it while vibedrive runs and restores the old format on exit.
- **AI CLIs no longer update themselves**: their built-in updaters run a plain `npm install -g`, which
  npm ≥ 11 installs without install scripts, leaving a broken CLI. vibedrive's daily update (with
  rollback snapshot) is now the only updater.
- **Menu launches AI CLIs in autonomous mode.**

## 2026.11.29.1

- Closing the terminal window now stops the container (`podman --init`; `setup-host.sh` installs catatonit).

## 2026.11.28.3

- Launcher no longer re-downloads the image at every start (compares the remote digest with all local digests).
- Web links from the container open in the PC's browser (printed as Ctrl+clickable links).
- Ads blocked: uBlock Origin Lite in Chrome plus a system-wide ad domain list.
- Maintenance: guided hardware test (speakers, microphone, screen, GPU).

## 2026.11.28.2

- CLIs that need install scripts (npm ≥ 11) now install correctly; a CLI that fails at start shows a message.
- New `vibedrive` command on the PC.
- Clearer first-run wizard and main menu.

## 2026.11.28.1

- First version: disk preparation, PC setup, container image with weekly build, `▶ vibedrive`
  launcher, in-container menu, first-run wizard and CLI catalog.
