<div align="center">

<img src="public/images/robust_logo_new.png" alt="Robust Virtual Tour Builder" width="420">

### Shoot the rooms in 360°. Link the doorways. Hand your client one file.

A local-first virtual tour builder for real estate. No per-tour fees, no hosted editor, and a finished tour that opens from a double-click.

<p>
  <a href="https://tobleron.github.io/robust-virtual-tour-builder/demo/lythwood-tour.html"><b>Walk the live demo</b></a>
  &nbsp;·&nbsp;
  <a href="#quick-start"><b>Quick start</b></a>
  &nbsp;·&nbsp;
  <a href="docs/INDEX.md"><b>Documentation</b></a>
  &nbsp;·&nbsp;
  <a href="https://github.com/tobleron/robust-virtual-tour-builder/issues"><b>Issues</b></a>
</p>

[![License: AGPL v3](https://img.shields.io/badge/license-AGPL%20v3-blue.svg)](LICENSE)
[![Latest release](https://img.shields.io/github/v/release/tobleron/robust-virtual-tour-builder?label=release&color=blue)](https://github.com/tobleron/robust-virtual-tour-builder/releases)
[![Stars](https://img.shields.io/github/stars/tobleron/robust-virtual-tour-builder?color=yellow)](https://github.com/tobleron/robust-virtual-tour-builder/stargazers)
[![Container image](https://img.shields.io/badge/ghcr.io-robust--virtual--tour--builder-blue)](https://github.com/tobleron/robust-virtual-tour-builder/pkgs/container/robust-virtual-tour-builder)
![Frontend](https://img.shields.io/badge/frontend-ReScript%20%2B%20React-1f1f1f)
![Backend](https://img.shields.io/badge/backend-Rust-b7410e)

</div>

<a href="https://tobleron.github.io/robust-virtual-tour-builder/demo/lythwood-tour.html"><img src="docs/images/tour-hero.jpg" alt="The Lythwood demo tour, opening on the field below the house"></a>

Robust Virtual Tour Builder is an open source web app that turns a set of 360° photos into an interactive property tour. You author it on your own machine, export it, and host the result wherever you like. A tour is a folder you serve, or a single self-contained HTML file you can send to a client and open offline.

It is built for real estate brokers, solo operators and small teams who would rather own the tour than rent it.

## See it

A real four-room tour, built from four 360° photos and opened straight from disk with no server and no network:

- **[Walk the demo tour](https://tobleron.github.io/robust-virtual-tour-builder/demo/lythwood-tour.html)** in your browser
- **[Open the same file from this repo](docs/demo/lythwood-tour.html)** - the copy that works offline

The glass panel is the tour's own control surface: looking mode, manual, semi-auto and auto navigation, and the room shortcuts. Every hotspot sits on a door or a gateway, so the tour is walked the way a person walks the house.

| Tour, as the client sees it | Authoring, in the builder |
| :---: | :---: |
| <img src="docs/images/tour-lounge.jpg" width="100%" alt="Lounge with a hotspot on the doorway"> | <img src="docs/images/editor-hotspot.jpg" width="100%" alt="Editor with a hotspot tag on a doorway"> |
| Numbered rooms, hotspots on the doorways, and a control panel the client can drive | Scenes listed by room name; place a hotspot by clicking the doorway it leads to |

| Publishing | The tour on the terrace |
| :---: | :---: |
| <img src="docs/images/editor-publish.jpg" width="100%" alt="Publish dialog with the package options"> | <img src="docs/images/tour-terrace.jpg" width="100%" alt="The terrace scene of the demo tour"> |
| Pick the package that fits the job, then export | Every room is a scene, and every scene is one photo |

## Why this instead of a hosted tour service

- **One file you own.** The tour is a file, not a subscription. Put it on any web host, or send it to the client and let them open it.
- **No per-space fee.** You are not billed per tour, per room, or per view.
- **Your own 360 photos.** Any camera that exports a stitched equirectangular JPG works, including an Insta360.
- **It keeps working.** No account, no connection, no service that can change its terms on you.

The app is free for individual brokers, including commercial use of the tours they build. See [License](#license) for the two cases that need a commercial agreement.

## Quick start

### Docker (nothing to build)

You need Docker with the Compose plugin, and nothing else.

```bash
git clone https://github.com/tobleron/robust-virtual-tour-builder.git
cd robust-virtual-tour-builder
printf 'JWT_SECRET=%s\nSESSION_KEY=%s\n' "$(openssl rand -hex 32)" "$(openssl rand -hex 32)" > .env
docker compose up -d
```

Open `http://localhost:8080`. A fresh install has no owner yet, so every page redirects to `/setup`, where you create the first account.

The `vtb-data` volume holds the database and every uploaded photo, so that volume is the instance and should be backed up. Do not publish the container port straight to the internet: `/metrics` has no authentication, so put a reverse proxy in front of it. Every variable, bind mount, upgrade and backup step is in [docs/operations/container-deployment.md](docs/operations/container-deployment.md).

### From source (the local builder)

You need `git`, Node 20+, Rust with `cargo`, and `ffmpeg` for teaser videos.

```bash
git clone https://github.com/tobleron/robust-virtual-tour-builder.git
cd robust-virtual-tour-builder
./scripts/setup-local-builder.sh        # Windows: ./scripts/setup-local-builder.ps1
```

The setup script installs what is missing where it can, generates `config/builder.runtime.toml` and `backend/.env.local-builder`, builds the release frontend and backend, and starts the builder as a single server on one host and port. Open `http://127.0.0.1:8080`.

After the first setup, start it with:

```bash
npm run start
```

Runtime settings live in `config/builder.runtime.toml`. To host the builder on a VPS instead of your laptop, change `profile`, `host`, `port` and `base_url` there; the launcher prints a one-time setup URL when no owner account exists yet. On local installs, `/local-reset` restarts first-time setup without wiping your projects.

Full setup details: [docs/operations/local-builder-setup.md](docs/operations/local-builder-setup.md).

## From camera to client

Tested with the **Insta360 X3**. Any camera works if it exports a stitched equirectangular JPG.

1. **Shoot** each room in 360° photo mode, at a steady height, usually eye level or slightly above.
2. **Export** each photo as a stitched equirectangular JPG (a flat 2:1 panorama) from the Insta360 app or Insta360 Studio. Raw dual-fisheye `.insp` files need exporting first.
3. **Upload** the JPGs as scenes. JPG, PNG and WebP are accepted, and a 2:1 upload is checked for you.
4. **Organize** scenes into floors, name them by room, and link them with hotspots on the doorways.
5. **Publish** and pick the package:
   - **Web package** for hosting. It is a folder of files that has to be served over HTTP; opening `web_only/index.html` from a double-click shows a warning instead of the tour, because a browser will not load the images from `file://`.
   - **Standalone package** for handing over. It is `desktop/index.html` inside the ZIP: one self-contained file with the player and every image inlined. Send it, put it on a USB stick, or open it on the spot.
   - Tick both and you get `..._web_standalone.zip`.

The package name says which one you have: `Export_RMX_<tour>_v<version>_web.zip`, `..._standalone.zip`, or `..._web_standalone.zip`.

Uploads are converted to **WebP at 4K, 2K and HD** as part of the upload, which is what keeps a package small enough to send while your camera JPGs stay at full quality. Exporting a four-scene tour takes about two and a half minutes on a laptop, and the progress dialog sits at 75% for most of it while the package is built. That is normal, not a hang.

There is a [YouTube walkthrough](https://www.youtube.com/watch?v=vs6D9xw4wZA) of the flow end to end.

## What it does

**Authoring**
- Scenes, floors, labels and hotspots, with traversal decided by how the rooms connect
- Hotspot numbering is not stored: it is recomputed by walking the tour from the first scene, so the numbers always match the route a visitor takes
- A dual-viewer scene transition system that cross-dissolves between rooms instead of cutting
- A per-scene working view for the session, so switching rooms and coming back lands where you left the camera, without touching the authored view
- A teaser video generated from the same project

**Publishing**
- A web package, a standalone single-file package, or both in one ZIP
- Self-contained tours that open offline, with no account and no network

**The server**
- Local-first persistence, autosave and recovery, with project import and export carrying a format version
- Auth with rate limiting, a health endpoint, and metrics
- One origin serving both the UI and the API in the stable local-builder path

**The media pipeline**
- Panorama ingest with EXIF analysis, thumbnails and geocoding
- WebP derivatives at three sizes, so a tour loads quickly on a phone

## Architecture

| Layer | Stack |
| --- | --- |
| Frontend | ReScript 12, React 19, Rsbuild, Tailwind CSS 4 |
| Backend | Rust, Actix Web, SQLx, SQLite |
| Tests | Vitest and Playwright, plus Rust unit tests |
| Delivery | Docker image on GHCR, GitHub Actions CI |

Core patterns: a centralized reducer on the frontend, FSM-driven navigation and lifecycle, the dual-viewer scene transition system, local-first persistence and recovery, and a Rust backend split along project, media and auth boundaries.

- [MAP.md](MAP.md) - where everything lives
- [DATA_FLOW.md](DATA_FLOW.md) - how data moves through the main flows
- [docs/architecture/overview.md](docs/architecture/overview.md) - the system shape

## Documentation

| If you want to | Read |
| --- | --- |
| Install and run it | [docs/operations/local-builder-setup.md](docs/operations/local-builder-setup.md) |
| Run it in Docker | [docs/operations/container-deployment.md](docs/operations/container-deployment.md) |
| Host it on a server | [docs/operations/deployment.md](docs/operations/deployment.md) |
| Watch it in production | [docs/operations/monitoring.md](docs/operations/monitoring.md) |
| Understand the code | [docs/architecture/INDEX.md](docs/architecture/INDEX.md) |
| Work on the project | [CONTRIBUTING.md](CONTRIBUTING.md), [DEVELOPERS_README.md](DEVELOPERS_README.md) |
| Use the API | [docs/api/INDEX.md](docs/api/INDEX.md) |
| Check licensing | [docs/security/licensing.md](docs/security/licensing.md) |
| Fix a broken build | [docs/guides/troubleshooting.md](docs/guides/troubleshooting.md) |

The full index is [docs/INDEX.md](docs/INDEX.md).

## Contributing

Issues and pull requests are welcome. [CONTRIBUTING.md](CONTRIBUTING.md) has the requirements, the commands CI runs, and the branch and review rules; [DEVELOPERS_README.md](DEVELOPERS_README.md) covers setup and the dev stack.

Security problems go through [SECURITY.md](SECURITY.md) and GitHub private advisories, not public issues.

## License

[AGPL v3](LICENSE): free for any use, including commercial tours you sell. Two cases need a commercial agreement, described in [LICENSE_COMMERCIAL](LICENSE_COMMERCIAL):

- embedding the builder in a proprietary product
- paid support or a custom rollout

Read [docs/security/licensing.md](docs/security/licensing.md) for the plain-language version.

## Support the project

The project is maintained by **Arto Kalishian**. The most useful support is to use it in real work, tell other brokers about it, and star the repository.

If you want to fund maintenance time, hosting and tooling:

- **PayPal:** `arto.eg@gmail.com`
- **Bitcoin (BTC):** `bc1q5z7lajjcj2p729w2znekr8yqfds8vys8rn6cun`
- **Litecoin (LTC):** `ltc1qv94sxtpjtylu2fc5qu3rx9245has83p2a4zjdq`
- **Monero (XMR):** `89HKiL5Gb9KWvpJxtwEciKYBBzSkpT6MxEi4hirE5ZRV9hCqeoUk4BDY11pjuE4wpvNZCANJmk13WHmpKZckTiJj5W3yQm8`
- **Ethereum (ETH):** `0xEb046A1434Fe8AB3c5AAf10AA68Cc4DAB7038acc`
- **Solana (SOL):** `Cu4CxpSwGG9pw2fNMuboGouC3A3USBJ6mfaUX6W9uPtD`

Commercial and implementation inquiries: `arto.eg@gmail.com`.
