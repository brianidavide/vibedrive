# vibedrive

**Your whole AI coding setup on an external SSD.** Plug it into a Linux x86_64 PC, double-click, pick your AI CLI and your project, and work. The PC lends its CPU, RAM, GPU, audio and screen. Everything that's yours (logins, API keys, memories, code) stays on the disk, encrypted, and leaves with you.

🇮🇹 [Leggimi in italiano](README.it.md)

> **Status: early but usable.** Disk preparation, host setup, the container image and the `▶ vibedrive` launcher work. See [Roadmap](#roadmap) for what's next.

---

## Why

With Claude Code, Codex, Gemini CLI and friends on several machines, every machine means reinstalling the CLIs, logging in again, copying `.env` files around, and losing the agents' memory files. vibedrive puts all of that on a single external disk:

- **Portable:** same environment, same logins, same memories on every PC.
- **Isolated:** the AI agents run in a container. They can't see the host's home folder or the host's container engine. They only see the disk.
- **Full hardware:** the launcher passes through GPU acceleration (AMD, Intel, NVIDIA), audio and microphone, and the screen (Wayland/X11) on every start, for GUI apps, browsers and voice features.
- **Leaves almost nothing behind:** on the host there's Podman, the `vibedrive` command and the container image, which you can remove from the menu.

## What you need

- An external SSD/NVMe, ideally USB 10 Gbps or faster, 500 GB or more. **It will be erased.**
- One or more Linux x86_64 PCs. Supported out of the box: Arch/EndeavourOS/Manjaro, Debian/Ubuntu/Mint, Fedora, openSUSE. Windows and macOS are not supported: they cannot open the VIBE partition (LUKS2 + ext4), and the launcher needs a Linux host's GPU, display and audio (PipeWire). On those systems only DATA is readable. A port is not planned; the repository is public for anyone who wants to work on one.
- Internet the first time on each PC, to download the image. After that it also works offline, from a backup copy kept on the disk.

## What lives where

| Layer | Where | What | Travels with you? |
|---|---|---|---|
| **Image** | each PC, downloaded from `ghcr.io/brianidavide/vibedrive` | system tools, identical for everyone: git, gh, compilers, Python/Go/Rust/Node, mise, Qt 6, Chrome (with uBlock Origin Lite and Privacy Badger), [Reasonance](https://github.com/RSNNC/reasonance-build), Wine, Podman, virtual displays & recording | no need, it's the same everywhere |
| **`home/`** | the disk (encrypted) | the AI CLIs *you* choose, fast-moving tools (e.g. wrangler), **all logins**, **agent memories** (`~/.claude`, `~/.codex`, …), your settings | ✅ |
| **`projects/`** | the disk (encrypted) | your repositories and their `.env` files | ✅ |
| **DATA** | the disk, *unencrypted* exFAT (optional) | archive and file exchange with Windows/macOS. Read-only inside the container, except one `exchange/` folder | ✅ |

## Disk layout

```
DATA  (exFAT, optional)       readable from any OS
VIBE  (LUKS2 + ext4)          asks for the password when plugged in
├── ▶ vibedrive               double-click to start
├── setup-host.sh             prepares a PC (installs Podman etc.)
├── vibedrive/                launcher, config, offline image backup, logs
├── home/                     → /home/dev in the container
└── projects/                 → /workspace in the container
```

## Getting started

### 1. Prepare the disk (once)

```bash
git clone https://github.com/brianidavide/vibedrive
cd vibedrive
sudo ./prepare-disk.sh
```

The script only lists **external** disks, shows what's on the one you pick, and asks you to type the disk's name before erasing anything. Then it asks you to choose the encryption password. **If you lose that password, the VIBE partition can't be recovered.**

### 2. Prepare each PC (once per PC)

Plug the disk in, open **VIBE** from your file manager (it asks for the password), then from that folder:

```bash
./setup-host.sh            # installs what's missing, then runs a real container test
./setup-host.sh --check    # only checks, changes nothing
```

It installs Podman and friends with your distro's package manager, sets up rootless containers and the NVIDIA toolkit if needed, and checks GPU, audio and display. It also installs the `vibedrive` terminal command (in `~/.local/bin`, no admin rights). Optionally it adds a menu icon and a "disk connected, start vibedrive?" notification. Running it again is safe.

### 3. Work

Double-click `▶ vibedrive` (your file manager may ask whether to *run* it: say yes). You get a status summary (PC ready? image up to date? launcher up to date? disk space?). If the PC isn't prepared yet, it offers to do it for you.

The first time, a guided setup asks which AI CLIs and tools to install on the disk (Claude Code, Codex, Gemini CLI, Qwen Code, OpenCode, wrangler…). It also sets up git and GitHub and walks you through the logins. Then: pick the CLI, pick the project (or create one, or clone from GitHub), work. When the CLI exits you're back in the menu.

**Window or terminal:** the menu offers [Reasonance](https://github.com/RSNNC/reasonance-build) first: a window with chat, preview and voice over the same AI CLIs you installed, with their logins. Every CLI is still there to use in the terminal. The menu puts first whatever you opened last.

Opening `▶ vibedrive` again while it's running opens a second session in the same container. Every window is an equal session: closing one ends only that session, and the container stops when the last window closes. Rolling back or removing the image from the menu waits until the other windows are closed.

**From a terminal:** type `vibedrive` in any terminal: it unlocks and mounts the disk if needed and starts the container. If you're inside `projects/<name>` on the disk, it opens that project directly; `vibedrive claude` (or `codex`, `reasonance`, …) also skips the menu and starts it there.

The list of installable CLIs is in [`vibedrive/container/catalog.tsv`](vibedrive/container/catalog.tsv): add a line to add one.

## How updates work

- **Image:** GitHub Actions rebuilds it every week, runs a smoke test, and **publishes only if the test passes**. The launcher pulls new versions in the background, and you can roll back to the previous one.
- **AI CLIs:** they live in `home/` on the disk and vibedrive updates them once a day (their own self-updaters are turned off). If an update breaks something, you can roll back.
- **Reasonance:** the first time you open it from the menu, vibedrive puts it in `home/` on the disk (about 45 MB). From then on, at every start of the menu, it checks GitHub for a new version. It installs it only if its signature matches Reasonance's key and the image has the libraries it needs. ⚙ Maintenance rolls back to the previous version and pauses the automatic update until the next day. Until it is on the disk, the image's copy opens.
- **Launcher and scripts on the disk:** versioned in [`VERSION`](VERSION) (`YYYY.MM.DD.N`, see [CHANGELOG.md](CHANGELOG.md)). When GitHub has a higher version, the launcher asks before updating itself and keeps the previous one in `vibedrive/previous/`.

## Links and ads

- **Links** opened from inside the container (logins, `gh`, …) are printed in the terminal: Ctrl+click opens them in the PC's own browser, where you're already logged in.
- **Privacy:** vibedrive turns off the usage statistics, error reports and feedback uploads of the AI CLIs, and keeps claude.ai connectors, artifacts and ChatGPT apps off (switch in ⚙ Maintenance). Whether your conversations train the models is a setting of your online account: the menu tells you where it is when you log in. Where a CLI has no personal instructions file, vibedrive writes one that asks for disagreement over flattery and for saying what was verified.
- **Disk space:** ⚙ Maintenance → Free up disk space lists what can go without losing anything (build caches, download caches, worktrees already on GitHub), shows how much it frees and asks before removing. It never touches screenshots, tests, videos or conversations.
- **Ads** are blocked in two ways: uBlock Origin Lite and EFF Privacy Badger come preinstalled in the container's Chrome. A list of about 80,000 ad and tracker domains ([StevenBlack/hosts](https://github.com/StevenBlack/hosts)) is blocked for every program in the container, including headless browsers and scrapers. Turn it off from ⚙ Maintenance when you need to test your own site's analytics or ads.

## Security notes

- VIBE is encrypted with LUKS2. The password is typed by you and never stored anywhere.
- The container never sees your host home folder or the host's Podman/Docker socket.
- Inside the container you have passwordless `sudo`. The container *is* the sandbox.
- DATA is not encrypted: don't put secrets or repositories there (exFAT also has no permissions or symlinks).
- Unplugging without unmounting can corrupt DATA (exFAT has no journal). Always eject first.

## Customizing

Fork the repository, edit `image/Containerfile`, and the workflow publishes the image as `ghcr.io/<you>/vibedrive`. Package visibility must be **public** so that PCs can pull it without logging in.

## Roadmap

- [x] Disk preparation (`prepare-disk.sh`)
- [x] Host preparation and checks (`setup-host.sh`)
- [x] Container image, weekly build + smoke test + publish
- [x] `▶ vibedrive` launcher: status summary, CLI and project menu, maintenance menu
- [x] First-run wizard: choose the AI CLIs, guided logins, daily auto-update with rollback
- [x] Offline image backup on the disk
- [ ] Persona testing toolkit (virtual display, screenshots, input, video), Wine
- [ ] Nested containers (docker-compose projects) and per-distro builds
- [ ] "Fresh PC" test following only the README

## License

vibedrive: [MIT](LICENSE).

The image includes Reasonance, under the SANSEVIERIA Fair License 1.0 (free to use and to redistribute). Its licence and NOTICE are in `/usr/share/licenses/reasonance-bin/` in the image, and its source is at [github.com/RSNNC/reasonance-build](https://github.com/RSNNC/reasonance-build).
