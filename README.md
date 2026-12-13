# Drive Speed

[Open Drive Speed in your browser](https://carlosguerrero.com/app/drive-speed)

Drive Speed measures sequential write and read throughput on macOS and in the browser. Both apps prepare a 64 MB temporary file on the selected drive, measure Read first, then measure Write at the selected size. The elapsed time includes preparation. Speed calculations exclude it. Both gauges run from 0 to 4,000 MB/s. Faster readings fill the arc while the number shows the full measured speed.

## Install on macOS

Select **Install for Apple Silicon** in the web app, or use the commands below. You need an Apple Silicon Mac with macOS 14 or later and [Homebrew](https://brew.sh/).

Quit any running copy of Drive Speed. Run these commands in Terminal and review the [cask](Casks/drive-speed-app.rb) and [formula](Formula/drive-speed.rb) if Homebrew asks for trust.

```sh
brew tap guerrerocarlos/drive-speed https://github.com/guerrerocarlos/drive-speed.git
brew install guerrerocarlos/drive-speed/drive-speed guerrerocarlos/drive-speed/drive-speed-app
drive-speed
```

Open **Drive Speed** in Applications or run `drive-speed` in Terminal. The cask installs the prebuilt Apple Silicon app through the formula and creates a shortcut that follows Homebrew upgrades. It respects Homebrew’s `--appdir` option and leaves existing apps in place. Homebrew verifies the release checksum. The app is ad hoc signed and has no Developer ID signature or Apple notarization.

Already installed the formula? Run `brew update` and then the install command above to add the icon. Installing the formula alone provides the app and Terminal launcher without the Applications shortcut.

### Updates

The top-right version number identifies the running build after relaunch. From version 1.1.0, Drive Speed checks the public GitHub Releases API at launch and hourly while idle. Choose **Drive Speed → Check for Updates…** to check immediately. A newer stable version adds a **New Version X.X.X** button to the window. Checks need no GitHub login and send no benchmark results or drive names.

For a Homebrew installation, click the button and choose **Install & Relaunch**. Drive Speed runs a targeted Homebrew upgrade in the background. It checks the new bundle’s identity, version and signature before launching it and closing the old window. Updates wait until your benchmark finishes and never install without your action.

Standalone copies show Homebrew setup instructions. If you originally installed with `--HEAD` or have version 1.1.0 or earlier, quit the app and run these commands once to switch to binary updates. The same commands also work for manual upgrades.

```sh
brew update
brew upgrade guerrerocarlos/drive-speed/drive-speed
```

To remove the shortcut, run `brew uninstall --cask guerrerocarlos/drive-speed/drive-speed-app`. Homebrew may also remove the formula if it was installed only as a dependency. If the app remains installed, run `brew uninstall guerrerocarlos/drive-speed/drive-speed`.

## Browser app

On Windows or Linux, open the site in Chrome or Edge and select **Install app**. The installed web app can run offline once its files have been cached. To apply an update, close all Drive Speed tabs and windows and reopen the app.

Select **Choose folder** in desktop Chrome or Edge to test a writable folder on a specific drive. For a quick check, **Browser storage** uses the site's private filesystem on this device. The default web write size is 256 MB. The benchmark runs locally in a worker and does not upload test data.

Browser and operating system caches can make read speeds higher than physical drive speeds. Browser storage uses a synchronous file handle with a flush when available. Folder tests read the prepared file in chunks and time the subsequent write through stream close. The browser cannot request the same uncached I/O as the native app.

Keep the tab open until the test finishes or stops so the app can clean up. After an unexpected interruption, check the selected folder for a leftover `drive-speed-<uuid>.tmp` file.

### Run locally

The browser app has no runtime dependencies. Run `python3 -m http.server 8177 --bind 127.0.0.1 --directory web` and open [localhost](http://127.0.0.1:8177/app/drive-speed/). With Node 22 and Chrome installed, run `cd web && npm ci && npm test` for the headless tests. They exercise both I/O paths in a temporary Chrome profile, simulating folder selection with a browser-managed directory.

The [personal site](https://github.com/guerrerocarlos/carlosguerrero.com) publishes an unchanged copy of `web/app/drive-speed/` in `public/app/drive-speed/` via W7S. After changing web assets, run `node web/revision.mjs`. Publish `web/app/drive-speed-sw.js` alongside the folder at `public/app/drive-speed-sw.js` so the worker covers the exact route without a trailing slash.

## Native macOS app

Build the SwiftUI app on macOS 14 or later using the instructions below.

Open **dist/Drive Speed.app**, select a drive and write size, and click **Start Test**. Press Space to start or stop. If a drive's root directory is protected, use **Choose Folder…** to select a writable folder on it. The startup volume entry uses your home folder.

### How it works

- Each run writes and flushes 64 MB for the read test, reads it once, then resets the same temporary file and writes 1 GB by default. The short read sample can be more sensitive to caching than a sustained read. Allow at least 32 MB of extra free space.
- The worker transfers up to 4 MiB per operation using a page-aligned random buffer with a different offset in each page. It requests uncached I/O with `F_NOCACHE` and uses `F_FULLFSYNC` or, where unsupported, `fsync`.
- Each gauge shows the average for its phase, in decimal MB/s. The final write rate includes the flush.
- The app unlinks the file immediately when supported. Otherwise it retries deletion after closing it. Wait for completion or cancellation before ejecting a drive. A pending system I/O operation can delay cancellation.
- These results include the filesystem, connection and any controller or server caching. A network share measures the entire path to the server. Use a larger write size and compare multiple runs for more stable write results.

### Build and test

With Xcode and Swift 6 installed, run the following from the project directory.

```sh
swift test -c release
./build.sh
open "dist/Drive Speed.app"
```

The build script generates the icon and ad hoc signs the app for local use. The package has no external dependencies. Open `Package.swift` in Xcode to edit the project.

## Releases

Bump `VERSION` (major.minor.patch), run `node web/revision.mjs` to stamp the web version and cache, and push to main to trigger [Release Drive Speed](.github/workflows/release.yml). The workflow runs Swift and browser tests, builds a disk image and a Homebrew archive from the same Apple Silicon app and publishes a [GitHub release](https://github.com/guerrerocarlos/drive-speed/releases/latest) with a changelog and SHA-256 checksums. After publishing, the workflow updates the Homebrew formula and cask on main and tests installation on a clean Mac runner. Use the manual workflow to retry an unpublished version. Existing tags are skipped. For local packaging, run `./build.sh && Scripts/package-macos.sh`.
