# Robust Virtual Tour Builder

[![The Lythwood demo tour, opening on the field below the house](docs/images/tour-hero.jpg)](https://tobleron.github.io/robust-virtual-tour-builder/demo/lythwood-tour.html)

**Walk a real tour:** [open the demo in your browser](https://tobleron.github.io/robust-virtual-tour-builder/demo/lythwood-tour.html) or [open the same file from this repo](docs/demo/lythwood-tour.html). Four rooms, one HTML file, works offline.

![License](https://img.shields.io/badge/License-AGPL_v3-blue.svg)
![GitHub Stars](https://img.shields.io/github/stars/tobleron/robust-virtual-tour-builder)

<!-- METADATA_START -->
<!-- Version: 5.4.1 (Build 0) | Directing Developer: Arto Kalishian | Release Date: December 6, 2026 -->
<!-- METADATA_END -->

Robust Virtual Tour Builder is an open source local-first web app for creating, exporting, and delivering interactive 360 virtual tours. It is built first for real estate brokers, solo operators, and small teams who want to turn panoramic photo shoots into client-ready web tours without depending on a heavy hosted editor.

The stable adopter path is the `main` branch.

## What This App Is

The builder runs on your local machine by default. It is where you author scenes, floors, hotspots, labels and exports, and it keeps project state with you.

- build interactive real estate tours from 360 photos
- organize scenes, floors, labels, hotspots and traversal, and supervise navigation with structured cancellation and retry
- export a tour package whose standalone build is one self-contained HTML file
- generate teaser/video content from the same project, with EXIF analysis, thumbnails and geocoding in the media pipeline
- keep local persistence, recovery and package import/export under one lifecycle, with auth, rate limiting and health endpoints in the same server

## Who This Is For

This project is especially suited for:

- **individual real estate brokers** who want to create web-based virtual tours for customers
- freelance or solo operators who prefer to keep project authoring local
- brokers who want tour authoring and promo teaser generation in one workflow
- brokerages or teams evaluating a self-hosted tour-building stack

## Coming from Matterport?

If you have been paying per space to host tours, here is the difference in plain terms:

- **One HTML file you host yourself.** The tour is a file, not a subscription. Put it on any web host, or send it to the client and let them open it.
- **No per-space fee.** You are not billed per tour, per room, or per view.
- **Your own 360 photos.** Any camera that exports a stitched equirectangular JPG works, including an Insta360.
- **Export and send.** Build the tour locally, export it, and hand it over. The file keeps working with no account and no connection.

The [demo tour](docs/demo/lythwood-tour.html) is exactly what a client receives.

The app is completely free for individual real estate brokers, including commercial use for their own work. Brokerages, larger teams and implementation partners who need support or a custom rollout should contact directly. If the project helps you, the most useful support is to use it in real work, share it with other brokers, and star the repository.

## See It

A tour is one HTML file. This is a real four-room tour built from four 360 photos, opened straight from disk with no server and no network:

[![The Lythwood demo tour opened on the terrace](docs/images/tour-terrace.jpg)](docs/demo/lythwood-tour.html)

- [Open the demo tour](docs/demo/lythwood-tour.html) (in the repo, works offline)
- [Open it on the web](https://tobleron.github.io/robust-virtual-tour-builder/demo/lythwood-tour.html)

The copy in this repo always works offline, with no account and no connection. The web link above is a convenience and may be withdrawn at any time.

The glass panel on the left is the tour's own control surface: looking mode, manual, semi-auto and auto navigation, and the room shortcuts. Every hotspot sits on a door or a gateway, so the tour is walked the way a person walks the house.

| Lounge | Bedroom | Back in the lounge |
| --- | --- | --- |
| ![Lounge with a hotspot on the door](docs/images/tour-lounge.jpg) | ![Bedroom with a hotspot on the door](docs/images/tour-bedroom.jpg) | ![Returned to the lounge](docs/images/tour-lounge-return.jpg) |

### Building it

Scenes are listed by room name, the room name tag sits at the top of the view, and a hotspot is placed by clicking the doorway it leads to:

![Editor with a hotspot tag on a doorway](docs/images/editor-hotspot.jpg)

### Exporting it

Publishing asks which package you want, and the two are for different jobs:

- **Web package** - for hosting. It is a folder of files that has to be served over HTTP; opening `web_only/index.html` from a double-click shows a warning instead of the tour, because a browser will not load the images from `file://`.
- **Single file that opens by double-click** (the standalone package) - for handing a tour over. It is `desktop/index.html` inside the ZIP: one self-contained file with the player and every image inlined, no server, no account, no connection. Send it, put it on a USB stick, or open it on the spot.

The package name says which one you have: `Export_RMX_<tour>_v<version>_web.zip`, `..._standalone.zip`, or `..._web_standalone.zip` when you ticked both:

![Publish dialog with the package options](docs/images/editor-publish.jpg)

Exporting a four-scene tour takes about two and a half minutes on a laptop, and the progress dialog sits at 75% for most of that while the package is built. That is normal, not a hang. A [YouTube walkthrough](https://www.youtube.com/watch?v=vs6D9xw4wZA) shows the flow end to end.

## Why This Project

- **Local-first editing:** keep working project state on your machine by default
- **Single-server stable runtime:** the stable builder path serves UI and API from one origin
- **Structured authoring model:** scenes, floors, hotspots, traversal, and publishing are all part of one workflow
- **Typed architecture:** ReScript frontend and Rust backend reduce whole classes of runtime mistakes

## How to Use It

1. Install and start the local builder from the `main` branch.
2. Complete the first-time owner setup in the browser.
3. Upload panoramic scenes, organize floors/scenes, and add navigation hotspots.
4. Export the tour package and host it wherever you like. The ZIP contains `desktop/index.html`, a single self-contained file you can host or send on its own.
5. Optionally generate promotional teaser/video output from the same project.

## Insta360 Quick Start

Got an Insta360 camera (X3, X4, ONE X2, ONE RS 1-inch 360 and similar)? Here is the path from camera to client-ready tour:

1. **Shoot** each room or viewpoint in 360 photo mode. Keep the camera at a steady height, usually eye level or slightly above.
2. **Export** each photo as a stitched **equirectangular JPG** (a flat 2:1 panorama) from the Insta360 app or Insta360 Studio. Raw dual-fisheye `.insp` files need to be exported first.
3. **Set up the builder** with the [Stable Setup](#stable-setup) steps below.
4. **Upload** the JPG files as scenes. The builder accepts JPG, PNG and WebP.
5. **Link scenes** with hotspots, group them by floor, and add labels.
6. **Export** the tour package, and share it with your client. `desktop/index.html` inside it is the single file you can send.

The workflow is tested with the **Insta360 X3**. Any camera works as long as it exports a stitched equirectangular JPG.

**Output format.** The builder converts each upload to **WebP** at three sizes, 4K, 2K and HD, as part of the upload. That is what keeps a tour package small enough to send to a client, and it is why the JPG you upload can stay at full camera quality.

Tips:
- Use the highest quality export your camera offers. The builder converts and resizes on upload, so the detail is there when a client opens the tour full screen.
- Name files in walking order (`01-entrance.jpg`, `02-living-room.jpg`) so scenes stay organized.
- Something not working with your camera's files? [Open an issue](https://github.com/tobleron/robust-virtual-tour-builder/issues/new/choose) with your camera model and export settings.

## Docker Quick Start

If you would rather not build the app locally, run the published container image. You need Docker with the Compose plugin, and nothing else.

```bash
git clone https://github.com/tobleron/robust-virtual-tour-builder.git
cd robust-virtual-tour-builder
printf 'JWT_SECRET=%s\nSESSION_KEY=%s\n' "$(openssl rand -hex 32)" "$(openssl rand -hex 32)" > .env
docker compose up -d
```

Open `http://localhost:8080`. A fresh install has no owner yet, so every page redirects to `/setup`, where you create the first account.

`JWT_SECRET` and `SESSION_KEY` are required and the server refuses to start in production without them. The `vtb-data` volume holds the database and every uploaded photo, so that volume is the instance and should be backed up. Do not publish the container port straight to the internet: `/metrics` has no authentication, so put a reverse proxy in front of it.

Every variable, bind mount, upgrade, health check, backup/restore and troubleshooting step is in [docs/operations/container-deployment.md](docs/operations/container-deployment.md).

## Stable Setup

Use this if you want the repo to behave like the product, not like a dev sandbox.

### First Run

Clone the repo and stay on `main`, then run the setup script for your OS.

macOS / Linux:

```bash
./scripts/setup-local-builder.sh
```

Windows PowerShell:

```powershell
./scripts/setup-local-builder.ps1
```

What this does:
- installs missing local prerequisites through the supported package manager when possible
- generates `config/builder.runtime.toml` and `backend/.env.local-builder` with ready-to-run defaults
- builds the frontend and backend for production
- starts the builder as a **single server** on one host and port

Open `http://127.0.0.1:8080`.

### Daily Start

After first setup:

```bash
npm run start
```

Stable launcher behavior:
- expects the repo to run from `main`, and auto-switches to `main` only when the worktree is clean
- stops with guidance if branch switching would affect uncommitted work
- preserves incremental backend release builds
- serves both the UI and API from the same origin
- automatically moves to the next free local port if the configured port is already occupied

Runtime settings live in `config/builder.runtime.toml` and `backend/.env.local-builder`. The generated default binds `127.0.0.1:8080` with `profile = "local"`; for VPS-oriented hosting, edit `profile`, `host`, `port` and `base_url`, and the launcher prints a one-time setup URL for the first admin when no owner account exists yet.

On local installs, visit `/local-reset` to restart first-time setup. Auth-only reset preserves local projects by default; full reset is opt-in and wipes local project data. Full setup details: [docs/operations/local-builder-setup.md](docs/operations/local-builder-setup.md)

## Recommended Product Shape

For most adopters, the practical setup is to run the **builder locally**, keep editable project state local, and export finished tours to host them wherever you like. The repo also supports VPS-oriented builder hosting through runtime config, but the local-first builder remains the default recommendation.

## Architecture Snapshot

Core stack:
- **Frontend:** ReScript v12, React 19, Rsbuild, Tailwind CSS 4
- **Backend:** Rust, Actix-web, SQLx, SQLite
- **Testing:** Vitest and Playwright

Core patterns: a centralized reducer on the frontend, FSM-driven navigation and lifecycle, a dual-viewer scene transition system, local-first persistence and recovery, and a service-oriented Rust backend split along project, media and auth boundaries.

Key references:
- [MAP.md](MAP.md)
- [DATA_FLOW.md](DATA_FLOW.md)
- [docs/architecture/overview.md](docs/architecture/overview.md)
- [docs/project/mechanics.md](docs/project/mechanics.md)

## Documentation Map

Start here depending on intent:
- **Stable setup / hosting:** [docs/operations/local-builder-setup.md](docs/operations/local-builder-setup.md), [docs/operations/deployment.md](docs/operations/deployment.md)
- **Container:** [docs/operations/container-deployment.md](docs/operations/container-deployment.md), [docs/operations/container-image.md](docs/operations/container-image.md), [docs/operations/monitoring.md](docs/operations/monitoring.md)
- **Architecture:** [docs/architecture/INDEX.md](docs/architecture/INDEX.md)
- **Project behavior:** [docs/project/INDEX.md](docs/project/INDEX.md)
- **Security / auth / licensing:** [docs/security/INDEX.md](docs/security/INDEX.md)
- **API reference:** [docs/api/INDEX.md](docs/api/INDEX.md)
- **Docs root:** [docs/INDEX.md](docs/INDEX.md)

## Development & Contribution Guide

Start with [CONTRIBUTING.md](CONTRIBUTING.md) for the path from a fresh clone to a merged pull request, then [DEVELOPERS_README.md](DEVELOPERS_README.md) for setup, tooling and `_dev-system` guidance.

## License

AGPL v3, free for any use including commercial work; commercial terms exist only for embedding it in a proprietary product or for paid support.

Start here:
- [docs/security/licensing.md](docs/security/licensing.md)
- [LICENSE](LICENSE)
- [LICENSE_COMMERCIAL](LICENSE_COMMERCIAL)

## Contact

Maintained by **Arto Kalishian**, the original developer of Robust Virtual Tour Builder.

- Email: `arto.eg@gmail.com`
- Live demo: `https://tobleron.github.io/robust-virtual-tour-builder/demo/lythwood-tour.html`
- GitHub Issues: use the repo issue tracker for bugs and setup problems
- Commercial / implementation inquiries: contact directly by email

## Donations & Maintenance

This project is maintained solo by **Arto Kalishian**. If it is useful to your work, sharing it and helping more brokers discover it is already meaningful support.

Financial support helps cover maintenance time, hosting, tooling, and continued improvements for the open-source builder.

Preferred channels:
- **PayPal:** `arto.eg@gmail.com`
- **Bitcoin (BTC):** `bc1q5z7lajjcj2p729w2znekr8yqfds8vys8rn6cun`
- **Litecoin (LTC):** `ltc1qv94sxtpjtylu2fc5qu3rx9245has83p2a4zjdq`
- **Monero (XMR):** `89HKiL5Gb9KWvpJxtwEciKYBBzSkpT6MxEi4hirE5ZRV9hCqeoUk4BDY11pjuE4wpvNZCANJmk13WHmpKZckTiJj5W3yQm8`
- **Ethereum (ETH):** `0xEb046A1434Fe8AB3c5AAf10AA68Cc4DAB7038acc`
- **Solana (SOL):** `Cu4CxpSwGG9pw2fNMuboGouC3A3USBJ6mfaUX6W9uPtD`
