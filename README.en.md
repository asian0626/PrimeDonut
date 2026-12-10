# PrimeDonut

**Language**: [繁體中文](README.md) · [简体中文](README.zh-CN.md) · [English](README.en.md) · [日本語](README.ja.md) · [한국어](README.ko.md)

A native iOS multi-engine music app — bringing playlists and playback from **Spotify, YouTube Music, Apple Music and NetEase Cloud Music** together in a single app, with a BeansMusic-inspired minimal black UI and a highly customizable DIY player.

> **A personal research project** for private use. Not published on the App Store. Not an official client of any platform.

## Features

- **Four platforms in one app**: browse, search and play songs and playlists from all four services
- **Cross-platform matching / source switching**: the same song is matched across platforms (ISRC + title/artist similarity), with automatic fallback when playback fails
- **DIY player**: theme colors, wallpapers, layout editor, progress-bar styles, custom fonts
- **Dynamic lyrics**: 3D-tilt and other lyric styles, line-by-line sync, translated lyrics, aggregated lyric sources (LRCLIB and more)
- **Four UI languages**: Traditional Chinese, Simplified Chinese, English and Japanese (String Catalog, with full localization coverage tests)
- **Minimal black UI**: Discover / Search / Library / Me tabs plus a floating MiniPlayer

## Playback architecture

Playback is orchestrated by `UnifiedPlaybackCoordinator`; each platform implements the `PlaybackEngine` protocol. The fallback order is **Spotify → Apple Music → NetEase Cloud Music**:

| Platform | Playback method |
| --- | --- |
| Spotify | Official SpotifyiOS SDK (App Remote) — full tracks played through the Spotify app |
| YouTube Music | Full-page WKWebView web player (music.youtube.com + login cookies), with a built-in ad-blocking userscript |
| Apple Music | MusicKit |
| NetEase Cloud Music | Direct streaming via AVPlayer |
| Last resort | iTunes 30-second previews |

Layered structure: `Features` (UI) → `Domain` (models & protocols) → `Services` (platform providers, playback engines, lyrics, security) → `Persistence` (SwiftData store & settings).

## Requirements

- Xcode (the project is generated from `project.yml` with XcodeGen), iOS 17+ deployment target, Swift 6
- Your own developer credentials for each platform (see Setup) — this repo contains **no keys**

## Setup

1. Copy `PrimeDonut/Resources/Secrets.example.plist` to `Secrets.local.plist` and fill in your own values (Spotify Client ID/Secret, YouTube Data API Key, etc.). `Secrets.local.plist` is excluded by `.gitignore` and never committed.
2. Or sign in to each platform inside the app (the "Me" tab): Spotify via the official app authorization flow; YouTube Music / NetEase via web login cookies.
3. At runtime, all credentials are stored only in the device Keychain.

## Build & test

```text
open PrimeDonut.xcodeproj   # or regenerate from project.yml with XcodeGen
# Run (Cmd+R) in Xcode to install on a device
# Tests: Cmd+U (58 tests — playback coordination, cross-platform matching, localization coverage)
```

## Project structure

```text
PrimeDonut/
  App/           App entry point, dependency assembly (AppDependencies), localization
  Features/      Discover / Search / Library / Player / Profile / Settings / Auth / Root
  Domain/        Models & protocols (PlaybackEngine, MusicPlatformProvider)
  Services/      Playback / Providers / Lyrics / Security (Keychain)
  Persistence/   SwiftData models, LibraryActor, ConfigStore
  Resources/     Localizable.xcstrings, Assets, Secrets template
PrimeDonutTests/ Unit tests mirroring the modules above
docs/            Design documents and development notes
```

## Notes

- This is a personal research project using public or unofficial interfaces of the respective platforms; please comply with each platform's terms of service when using it.
- The YouTube Music web playback and the NetEase integration are research implementations and may break when those platforms change.
- This repository is a one-time snapshot upload: it does not include the local Git history, and binary assets (app icon PNGs, demo audio WAVs) are not included in the snapshot. All source code and documentation are complete.
- License: personal research project; no license granted (all rights reserved).
