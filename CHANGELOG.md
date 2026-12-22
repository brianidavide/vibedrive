# Changelog

Versions are dates: `YYYY.MM.DD.N` (N counts the releases of that day). The number lives in
[`VERSION`](VERSION); the launcher compares it with the one on GitHub and offers to update the
launcher and scripts on the disk when it is higher. Each version is also a git tag (`v2026.12.01.1`)
and a GitHub release, created automatically when `VERSION` changes on `main`.

The container image is versioned separately: it is rebuilt every week and tagged with its build date
on GHCR (`ghcr.io/brianidavide/vibedrive:YYYYMMDD`, plus `:latest`).

## 2026.12.22.2

- **Privacy defaults**: at every start of the menu vibedrive turns off what the AI CLIs send besides the
  conversation, wherever the user hasn't set it: Claude Code telemetry, error reports, `/feedback` and surveys;
  Codex analytics and `/feedback` uploads; Gemini and Qwen usage statistics; OpenCode session sharing. A value the
  user set is left as it is. Codex's `config.toml` is edited key by key (`toml-set.py`): the file changes only if it
  still parses afterwards.
- **claude.ai connectors and artifacts, ChatGPT apps: off by default**, with a switch in ⚙ Maintenance. On, every
  session could read the account's mail and documents or publish pages to claude.ai without being asked.
- **Training reminder at login**: model training is a setting of the online account that no file can change, so
  after logging in to Claude Code or Codex the menu says where to switch it off.
- **Standing instructions**: where a CLI has no personal instructions file yet (`~/.claude/CLAUDE.md`,
  `~/.codex/AGENTS.md`, `~/.gemini/GEMINI.md`, `~/.qwen/QWEN.md`, `~/.config/opencode/AGENTS.md`,
  `~/.config/lumo-cli/LUMO.md`), vibedrive writes one: disagree before acting when there is a reason, say what was
  verified, don't act human, publish nothing unless asked. An existing file is never touched.
- **Lumo CLI** is preselected at first start, next to Claude Code and Codex.

## 2026.12.22.1

- **⚙ Maintenance → Free up disk space**: lists what can go without losing anything and how much space it
  frees, then asks. Only three things: build folders marked as a cache (a `CACHEDIR.TAG` inside, like Rust's
  `target/`) untouched for 14 days; the npm, pip, uv and go download caches, cleaned with each tool's own command;
  git worktrees with nothing unsaved, whose last commit is on GitHub, untouched for 7 days and not open in any
  session. A worktree locked by a Claude Code session whose process is gone counts as free; a lock set by a person
  is respected. Screenshots, videos, tests, conversations and files git doesn't know are never touched: whether
  they still matter is up to each project. Everything removed is written to `~/.local/state/vibedrive/spazio.log`.
- **Disk space warning** at start now fires below 10% free (at least 20 GB) instead of below 20 GB: on a 1 TB disk
  20 GB is too late.

## 2026.12.16.1

- **Reasonance updates at every start**: until now it came only with the image, so a new
  version reached the menu with the Monday rebuild, up to a week later (2.1.0, 2.1.1 and 2.1.2 came out
  within three days). The first time you open Reasonance from the menu, vibedrive puts it on the disk
  (`~/.local/bin/reasonance`, about 45 MB); whoever never opens it downloads nothing. From then on, at every
  start of the menu, it reads `latest.json` of the latest Reasonance release in the background and downloads
  a new version if there is one; opening Reasonance right after the menu starts waits for that check. vibedrive
  installs a new version only if its minisign signature matches Reasonance's release key (the one the app's
  own updater uses) and the image has all its libraries; otherwise the previous version stays and the menu
  says why. ⚙ Maintenance → "Roll back Reasonance" goes back to the previous version and pauses the update
  for the rest of the day; "Update the CLIs now" became "Update the CLIs and Reasonance now"; the status
  screen shows the Reasonance version and whether it is the disk's or the image's. The image keeps its
  copy: it brings the libraries and opens when the disk has none (first open without internet).
  Reasonance's own updater is not turned off: run from `~/.local/bin` it may also offer an update, asking
  first; usually vibedrive has already installed it.
- **Image**: `openssl` is listed explicitly (the signature check uses it) and the smoke test checks that
  Ed25519 verification works.

## 2026.12.13.4

- **Fixed a runaway process loop that could take the whole PC down**: `xdg-open` in the container is a
  vibedrive script that is also `$BROWSER`. For anything that is not a web link or a file (for example a
  `mailto:` link clicked in the agents' Chrome), it handed the link to the real `xdg-open`, which falls back
  to `$BROWSER`, that is, back to the script: the two called each other without end, doubling at every step.
  On 2026-12-13 this ran up to the container's process limit, filled RAM and swap, and the system killed the
  desktop with every terminal in it. Now `mailto:`, `tel:` and other link schemes are printed in the terminal
  like web links (Ctrl+click opens them on the PC), the real `xdg-open` never gets the script as `$BROWSER`,
  and a guard stops any other loop at the second step.
- **Memory cap that follows the PC**: the container had no memory limit, so AI CLIs plus agent-driven
  browsers could use up the whole RAM; then the desktop (window manager, terminals) was what got killed,
  and every vibedrive window with it. The launcher now caps the container at the PC's RAM minus a reserve
  for the desktop (15%, at least 2 GB, at most 4 GB) plus at most 2 GB of swap: on a 14 GB PC about 12 GB,
  on a 40 GB PC about 36 GB. When the cap is reached, the kernel ends a process inside the container (usually
  a browser) and the desktop keeps working. The startup summary shows the cap in use. `MEM_LIMIT=20G` in
  `vibedrive/config.env` sets it by hand, `MEM_LIMIT=off` removes it. A container already open from an older
  launcher gets the cap when the next window joins it. PCs that don't let rootless Podman limit memory start
  without a cap and say so.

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
