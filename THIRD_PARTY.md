# Third-party components

This repository contains or downloads the following third-party components.

## OpenTTD

- Upstream: https://github.com/OpenTTD/OpenTTD (tag `16.0-RC3`)
- License: GNU General Public License v2.0 (see [COPYING.md](COPYING.md))
- The patches in [`patches/`](patches/) are derivative works of OpenTTD and are
  distributed under the same license.

## TinySoundFont

- Upstream: https://github.com/schellingb/TinySoundFont
- Files: `src/3rdparty/tinysoundfont/tsf.h`, `LICENSE`
  (added to the upstream tree by `patches/05-android-music.patch`)
- License: MIT
- Copyright (C) 2017-2025 Bernhard Schelling, based on SFZero,
  Copyright (C) 2012 Steve Folta

## TimGM6mb SoundFont

- Source package: https://deb.debian.org/debian/pool/main/t/timgm6mb-soundfont/timgm6mb-soundfont_1.3-5_all.deb
- File: `TimGM6mb.sf2` (downloaded by `scripts/fetch_assets.sh`, bundled in the APK)
- License: GNU General Public License v2.0
- Copyright: 2004 Tim Brechbill, 2010 David Bolton

## OpenGFX / OpenSFX

- OpenGFX 7.1: https://cdn.openttd.org/opengfx-releases/7.1/opengfx-7.1-all.zip
- OpenSFX 1.0.3: https://cdn.openttd.org/opensfx-releases/1.0.3/opensfx-1.0.3-all.zip
- License: GNU General Public License v2.0

## OpenMSX (not bundled)

- Optional music set downloaded through OpenTTD's in-game content downloader.
- https://www.openttd.org/downloads/openmsx-releases/latest
- License: GNU General Public License v2.0
