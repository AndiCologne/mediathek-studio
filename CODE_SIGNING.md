# Code Signing Policy

Free code signing provided by [SignPath.io](https://about.signpath.io), certificate by [SignPath Foundation](https://signpath.org).

## What is signed

Only the Windows installer (`MediathekStudio-Setup-*.exe`) and the programs it contains, built from this repository by GitHub Actions ([workflow](.github/workflows/windows.yml)). No third-party binaries are signed except the bundled [FFmpeg](https://ffmpeg.org) build (from [BtbN/FFmpeg-Builds](https://github.com/BtbN/FFmpeg-Builds)), which is shipped unmodified.

## Team roles

- Committers and reviewers: [AndiCologne](https://github.com/AndiCologne)
- Approvers: [AndiCologne](https://github.com/AndiCologne)

Every release is approved manually before signing.

## Privacy

This program does not transfer any personal information to the developer. It connects only to the services needed for its function (programme list, ratings, posters, broadcaster websites). Details: [Privacy Policy](PRIVACY.md).
