<div align="center">
  <img src="ohos/AppScope/resources/base/media/app_icon.png" width="88" alt="Readeck app icon">
  <h1>Readeck for HarmonyOS</h1>
  <p><a href="README.md">简体中文</a> · English</p>
  <p><strong>Save a link on your phone. Pick up where you left off on your MatePad.</strong></p>
  <p>
    <a href="https://github.com/seabodylibra/Readeck-flutter-ohos/releases/latest">Download HAP</a> ·
    <a href="README_OHOS_EN.md">Signing and installation</a> ·
    <a href="https://github.com/seabodylibra/Readeck-flutter-ohos/issues">Report an issue</a>
  </p>
</div>

Readeck for HarmonyOS is an open-source, unofficial client for [Readeck](https://readeck.org/), a self-hosted read-it-later service. Connect to your server to organize saved articles, read them offline or listen to them on your HarmonyOS phone or tablet.

> **Before you download**
> You’ll need a Readeck account, your server address and an ARM64 device running HarmonyOS 6.1.1 (API 24) or later. The release includes an **unsigned HAP**. You’ll need to sign it before installing it.

## Make time for your reading list

- **Save an article in a few taps.** Tap **+**, paste a link and add a title or labels. Group bookmarks into collections when you’re ready.
- **Keep your list in view.** On a wide screen, browse bookmarks on the left and read on the right. Open the next article without leaving the reader.
- **Read on the way to work.** Open an article while online to cache the text and any images that load. The app syncs your reading progress with Readeck while you’re connected.
- **Listen hands-free.** Adjust the playback speed and listen in Chinese, English or Italian using HarmonyOS text-to-speech. Voice availability depends on your device.
- **Find a passage again.** Add highlights and notes, then filter highlights by color or keyword. Adjust the font size, line spacing and background to suit your reading preferences.

## Get started

1. Download the file ending in `release-unsigned.hap` from [Releases](https://github.com/seabodylibra/Readeck-flutter-ohos/releases/latest). The same page includes `SHA256SUMS.txt` for verification.
2. Sign the HAP with your HarmonyOS debug certificate and install it. For a source build, follow the [DevEco Studio guide](README_OHOS_EN.md).
3. Enter your server’s base URL, such as `https://read.example.org`, without appending `/api`. Sign in through your browser or use a personal Readeck API token.
4. Tap **+** to save your first article. Look in the bottom-right corner on phones or at the top of the left navigation rail on wide screens.

## Privacy

The app has no ads or telemetry. HarmonyOS Asset Store protects your login credentials. Third-party AI summaries are off by default. The app sends article text to a summary provider only after you enable the feature and configure a provider.

## Device testing and feedback

On a MatePad Pro, we tested saving links, opening articles, syncing reading progress and deleting bookmarks with [version 0.3.4+6](https://github.com/seabodylibra/Readeck-flutter-ohos/releases/tag/v0.3.4-ohos-release-6). Very long documents can scroll slowly. During testing, submitting a search sometimes left the list unchanged. See the [test report in Chinese](TEST_REPORT.md) for measurements.

[Open an issue](https://github.com/seabodylibra/Readeck-flutter-ohos/issues) with your device model, HarmonyOS version, app version and steps to reproduce the problem. For layout issues, a public article URL helps. Hide private bookmarks, server addresses and tokens in screenshots.

## Development and credits

This port builds on [pviotti/readeck-flutter v0.3.4](https://github.com/pviotti/readeck-flutter/tree/91cf89c3d9ab49cd08594ba1d87131b10a8ba5f4). It uses Flutter for OpenHarmony and ArkTS to integrate with HarmonyOS. Thanks to the Readeck team and the upstream Flutter contributors. Licensed under [GPL-3.0-or-later](LICENSE).

[HarmonyOS build guide](README_OHOS_EN.md) · [Feature comparison (Chinese)](FEATURES.md) · [Dependencies (Chinese)](DEPENDENCIES.md) · [Upstream Android setup](https://github.com/pviotti/readeck-flutter/blob/91cf89c3d9ab49cd08594ba1d87131b10a8ba5f4/README.md)
