# Robust Virtual Tour Builder

A local-first app for turning 360° photos into interactive virtual tours you host yourself.

[![The Lythwood tour, seen from the terrace](docs/images/tour-terrace.jpg)](https://tobleron.github.io/robust-virtual-tour-builder/demo/lythwood-tour.html)

Open the [four-room demo tour](https://tobleron.github.io/robust-virtual-tour-builder/demo/lythwood-tour.html): built with this tool, one HTML file, works offline.

[![License](https://img.shields.io/badge/license-AGPL_v3-blue.svg)](LICENSE)
[![GitHub stars](https://img.shields.io/github/stars/tobleron/robust-virtual-tour-builder)](https://github.com/tobleron/robust-virtual-tour-builder/stargazers)

<!-- METADATA_START -->
<!-- Version: 5.4.1 (Build 0) | Directing Developer: Arto Kalishian | Release Date: December 6, 2026 -->
<!-- METADATA_END -->

## What it does

- Builds a tour from any stitched equirectangular JPG: scenes, floors, room labels, hotspots and navigation.
- Places hotspots by clicking the doorway they lead to, so the tour is walked the way a person walks the house.
- Exports a standalone tour: one self-contained HTML file with the player and the photos inlined.
- Exports a web package, and renders a WebM teaser from the same project.
- Keeps project state on your own machine: no account, no per-space fee, no hosted editor.

## Quick start

```bash
git clone https://github.com/tobleron/robust-virtual-tour-builder.git
cd robust-virtual-tour-builder
./scripts/setup-local-builder.sh
```

Open <http://127.0.0.1:8080> and create the first account. On Windows use `./scripts/setup-local-builder.ps1`; to run the published container instead, see [container deployment](docs/operations/container-deployment.md).

## Documentation

- [Docs index](docs/INDEX.md) — guides, architecture, API reference
- [Setup and local hosting](docs/operations/local-builder-setup.md)
- [Container image and deployment](docs/operations/container-deployment.md)
- [Contributing](CONTRIBUTING.md) and [developer guide](DEVELOPERS_README.md)
- Screenshots: [lounge](docs/images/tour-lounge.jpg), [bedroom](docs/images/tour-bedroom.jpg), [placing a hotspot](docs/images/editor-hotspot.jpg), [publish dialog](docs/images/editor-publish.jpg)

## Requirements, licence, limitations

**Requirements.** Docker with the Compose plugin, or Node.js and Rust; the setup script installs what is missing on macOS and Linux. Any camera that exports a stitched 2:1 equirectangular JPG works, including Insta360.

**Licence.** AGPL v3, free for any use including commercial work; commercial terms exist only for embedding it in a proprietary product or for paid support. See [LICENSE](LICENSE), [LICENSE_COMMERCIAL](LICENSE_COMMERCIAL) and [licensing notes](docs/security/licensing.md).

**Limitations.** It is not a hosted service, so you host the tour yourself. There is no live collaboration or cloud project sync. Exporting a four-scene tour takes about two and a half minutes on a laptop, and the progress dialog sits at 75% for most of that; that is normal, not a hang. The camera workflow is tested with an Insta360 X3.

## Support and contact

Maintained solo by Arto Kalishian. Email `arto.eg@gmail.com`, or use the [issue tracker](https://github.com/tobleron/robust-virtual-tour-builder/issues) for bugs and setup problems.

- **PayPal:** `arto.eg@gmail.com`
- **Bitcoin (BTC):** `bc1q5z7lajjcj2p729w2znekr8yqfds8vys8rn6cun`
- **Litecoin (LTC):** `ltc1qv94sxtpjtylu2fc5qu3rx9245has83p2a4zjdq`
- **Monero (XMR):** `89HKiL5Gb9KWvpJxtwEciKYBBzSkpT6MxEi4hirE5ZRV9hCqeoUk4BDY11pjuE4wpvNZCANJmk13WHmpKZckTiJj5W3yQm8`
- **Ethereum (ETH):** `0xEb046A1434Fe8AB3c5AAf10AA68Cc4DAB7038acc`
- **Solana (SOL):** `Cu4CxpSwGG9pw2fNMuboGouC3A3USBJ6mfaUX6W9uPtD`
