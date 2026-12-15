# Readeck for HarmonyOS · Installation and development

[Project overview](README_EN.md) · [简体中文](README_OHOS.md) · English

You’ll need an ARM64 phone or tablet running HarmonyOS 6.1.1 (API 24) or later and an account on a Readeck server.

## Install a release build

1. Download the unsigned HAP and `SHA256SUMS.txt` from the [same release](https://github.com/seabodylibra/Readeck-flutter-ohos/releases/latest).
2. Before signing, compare the SHA-256 hash with the entry for your file. In PowerShell, run the following from the download directory.

   ```powershell
   Get-FileHash -Algorithm SHA256 -Path .\*release-unsigned.hap
   Get-Content .\SHA256SUMS.txt
   ```

3. Use your HarmonyOS signing tool to sign the HAP with your own debug certificate and a provisioning profile that covers your device and the app’s bundle name, `org.readeck.flutter.readeck`. If you prefer to let DevEco Studio handle signing, follow the source build instructions below.
4. Enable developer mode and USB debugging on your device, connect it and accept the debugging prompt. Check that `hdc list targets` shows your device. Replace the example path with the signed file produced by your signing tool.

   ```powershell
   hdc install -r ".\your-signed-build.hap"
   ```

## Connect and read

Enter your Readeck base URL, including any deployment subpath. Leave off `/api`. Choose browser authorization (OAuth) or generate a personal API token in your Readeck web settings. Browser authorization returns to the app via `readeck://oauth/callback`.

- **Save a link.** Tap **+** or share a URL to Readeck from another app. If a network failure queues a bookmark, use the pending items banner to retry once you’re online.
- **Browse.** Use the navigation drawer on phones to switch between unread items, favorites, archived items and all bookmarks. Wide screens show navigation, the bookmark list and the reader side by side.
- **Read offline.** Open articles while connected so the app can cache the text and images. Adjust the font size, line spacing and background in the reader. Tap an image to zoom, add notes to highlights or listen with system text-to-speech.
- **Manage privacy.** HarmonyOS Asset Store protects credentials. Third-party AI summaries are disabled by default. Enabling summaries and configuring a provider allows article text to be sent to that provider.

## Build and sign with DevEco Studio

The Windows build for version `0.3.4+6` used Flutter for OpenHarmony `3.50.0+ohos-1.4.3`, Dart `3.14.0` and HarmonyOS SDK `26.0.0.105`. Set `FLUTTER_OHOS_SDK` to the Flutter SDK root and `DEVECO_STUDIO_HOME` to the DevEco Studio installation directory.

From the repository root, run one of the following commands in PowerShell 7. The [build script](scripts/build_ohos.ps1) resolves packages, applies HarmonyOS compatibility patches and runs Hvigor.

```powershell
pwsh -NoProfile -File scripts\build_ohos.ps1 -Mode release
# For a debug build
pwsh -NoProfile -File scripts\build_ohos.ps1 -Mode debug
```

1. Open the `ohos/` directory in DevEco Studio and connect your device with USB debugging enabled.
2. Go to **File → Project Structure → Project → Signing Configs**. Select **Automatically generate signature** and sign in with your Huawei developer account.
3. Use **Run** to install the app, or rebuild with signing configured and install the signed output from the repository root.

   ```powershell
   hdc install -r ohos\entry\build\default\outputs\default\entry-default-signed.hap
   ```

If the output directory contains only `entry-default-unsigned.hap`, check the signing configuration. Keep local certificates, passwords and any signing details in `ohos/build-profile.json5` out of commits.

## Test and maintain the port

Run static analysis and the isolated Readeck 0.23.6 integration suite from the repository root. The suite starts a local test server and can download its binary on first use.

```powershell
& "$env:FLUTTER_OHOS_SDK\bin\flutter.bat" analyze --no-pub
python scripts\readeck_integration_test.py
```

The port tracks [pviotti/readeck-flutter](https://github.com/pviotti/readeck-flutter) from `v0.3.4` (`91cf89c`). Check `git remote -v` for the upstream remote. On a fresh clone, add it once if missing.

```powershell
git remote add upstream https://github.com/pviotti/readeck-flutter.git
pwsh -NoProfile -File scripts\check_upstream.ps1
```

Review changes to native plugins and SQLite before merging upstream changes into `ohos-port`. Repeat analysis, integration tests and a device build after merging. See the [dependency notes in Chinese](DEPENDENCIES.md) and [license](LICENSE).
