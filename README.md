# Drive Speed

[Open Drive Speed in your browser](https://carlosguerrero.com/app/drive-speed)

Drive Speed measures sequential read and write throughput on Linux, macOS and in the browser. All three apps write one temporary file at the selected test size, then read that same file back. A 1 GB test measures one 1 GB write and one 1 GB read. Both gauges run from 0 to 4,000 MB/s. Faster readings fill the arc while the number shows the full measured speed.

## Install on Linux

Select **Download .deb** in the web app or download a native GTK build below. Run `uname -m` in a terminal if you’re unsure which processor you have.

| Processor | Debian or Ubuntu | Other Linux distributions with GTK 3 |
| --- | --- | --- |
| Intel or AMD (`x86_64`) | [amd64.deb](https://github.com/guerrerocarlos/drive-speed/releases/latest/download/DriveSpeed-linux-amd64.deb) | [amd64.tar.gz](https://github.com/guerrerocarlos/drive-speed/releases/latest/download/DriveSpeed-linux-amd64.tar.gz) |
| ARM64 (`aarch64`) | [arm64.deb](https://github.com/guerrerocarlos/drive-speed/releases/latest/download/DriveSpeed-linux-arm64.deb) | [arm64.tar.gz](https://github.com/guerrerocarlos/drive-speed/releases/latest/download/DriveSpeed-linux-arm64.tar.gz) |

Open the downloaded `.deb` or run the following in the download directory. The package adds **Drive Speed** to the applications menu.

```sh
sudo apt install "./DriveSpeed-linux-$(dpkg --print-architecture).deb"
drive-speed
```

For the archive, extract it into a new folder and run `./bin/drive-speed` there. The prebuilt files are tested on Ubuntu 24.04. If your system has older libraries, build from source below. For updates, open the information button and select **Get the latest version**, then install the new package or extract the new archive.

### Run a test

Choose **Test folder** and select a writable folder on the mounted disk, USB device, SD card or network share. The default is your home folder. Select a test size from 64 MB to 8 GB and click **Start Test**. Click **Stop Test** or press Escape to cancel. Wait for disk activity to finish before ejecting the drive.

The worker creates a private temporary file and unlinks it immediately. It requires at least 32 MB of extra free space. The timed write includes the flush. The worker then rewinds the same file for the read. It requests direct I/O with `O_DIRECT`. If a filesystem rejects it, the app uses buffered I/O, requests cache eviction before reading and flags the result. Device and network caches can still affect both speeds.

### Build and test on Linux

On Ubuntu or Debian, run the following from the repository root.

```sh
sudo apt install build-essential pkg-config libgtk-3-dev desktop-file-utils xvfb xauth
make -C linux test
./dist/linux/drive-speed
```

Use `sudo make -C linux install` for a local installation under `/usr/local`. Run `Scripts/package-linux.sh` to create a Debian package and tar archive in `dist/`. The [Linux tests](.github/workflows/linux.yml) exercise the benchmark, cancellation, cleanup, interface and package installation on both architectures.

## Install on macOS

Select **Download for Apple Silicon** in the web app, or use the command below. You need an Apple Silicon Mac with macOS 14 or later and [Homebrew](https://brew.sh/).

Run this command in Terminal and review the [formula](https://github.com/guerrerocarlos/homebrew-tap/blob/main/Formula/drive-speed.rb) if Homebrew asks for trust.

```sh
brew install guerrerocarlos/tap/drive-speed && drive-speed
```

Homebrew downloads and verifies the prebuilt app, then `drive-speed` opens it. Starting with 1.2.1, the Homebrew app creates a shortcut in `/Applications` on first launch. If that folder isn’t writable, it uses `~/Applications`. The shortcut follows upgrades. Existing apps and shortcuts stay in place. The app uses an ad hoc signature and has no Apple notarization.

Already have the shortcut cask? Keep it installed. It still manages your shortcut, including a custom `--appdir`. If you used the previous app-specific tap, follow the [one-time migration instructions](https://github.com/guerrerocarlos/homebrew-tap#moving-from-an-older-tap) before upgrading.

To restore a missing icon, run `drive-speed` and choose **Drive Speed → Add to Applications**. If you remove the shortcut, the app respects that choice on later launches.

### Updates

The top-right version number identifies the running build after relaunch. From version 1.1.0, Drive Speed checks the public GitHub Releases API at launch and hourly while idle. Choose **Drive Speed → Check for Updates…** to check immediately. A newer stable version adds a **New Version X.X.X** button to the window. Checks need no GitHub login and send no benchmark results or drive names.

For a Homebrew installation, click the button and choose **Install & Relaunch**. Drive Speed runs a targeted Homebrew upgrade in the background. It checks the new bundle’s identity, version and signature before launching it and closing the old window. Updates wait until your benchmark finishes and never install without your action.

Standalone copies show Homebrew setup instructions. If you originally installed with `--HEAD` or have version 1.1.0 or earlier, quit the app and run these commands once to switch to binary updates. The same commands also work for manual upgrades.

```sh
brew update
brew upgrade guerrerocarlos/tap/drive-speed
```

To uninstall, quit Drive Speed, move the app-created shortcut to the Trash and run `brew uninstall guerrerocarlos/tap/drive-speed`. Homebrew cannot remove a shortcut the app created. If you installed the older shortcut cask, run `brew uninstall --cask guerrerocarlos/tap/drive-speed-app` first. Homebrew may remove the formula automatically if it was installed only as a dependency.

## Browser app

In Chrome or Edge, choose **Download app** on Windows. On Linux, choose **Download .deb** and then **Download the web app instead**. The installed web app can run offline once its files have been cached. To apply an update, close all Drive Speed tabs and windows and reopen the app.

Select **Choose folder** in desktop Chrome or Edge to test a writable folder on a specific drive. For a quick check, **Browser storage** uses the site's private filesystem on this device. The default web test size is 256 MB. The benchmark runs locally in a worker and does not upload test data.

Browser and operating system caches can make read speeds higher than physical drive speeds. Browser storage uses a synchronous file handle with a flush when available. Folder tests time the write through stream close, then read the same file in chunks. The browser cannot request the same uncached I/O as the native app.

Keep the tab open until the test finishes or stops so the app can clean up. After an unexpected interruption, check the selected folder for a leftover `drive-speed-<uuid>.tmp` file.

### Run locally

The browser app has no runtime dependencies. Run `python3 -m http.server 8177 --bind 127.0.0.1 --directory web` and open [localhost](http://127.0.0.1:8177/app/drive-speed/). With Node 22 and Chrome installed, run `cd web && npm ci && npm test` for the headless tests. They exercise both I/O paths in a temporary Chrome profile, simulating folder selection with a browser-managed directory.

The [personal site](https://github.com/guerrerocarlos/carlosguerrero.com) publishes an unchanged copy of `web/app/drive-speed/` in `public/app/drive-speed/` via W7S. After changing web assets, run `node web/revision.mjs`. Publish `web/app/drive-speed-sw.js` alongside the folder at `public/app/drive-speed-sw.js` so the worker covers the exact route without a trailing slash.

## Native macOS app

Build the SwiftUI app on macOS 14 or later using the instructions below.

Open **dist/Drive Speed.app**, select a drive and test size, and click **Start Test**. Press Space to start or stop. If a drive's root directory is protected, use **Choose Folder…** to select a writable folder on it. The startup volume entry uses your home folder.

### How it works

- The default test size is 1 GB. Each run writes and flushes the selected size, then rewinds and reads the same file once. Allow at least 32 MB of extra free space.
- The worker transfers up to 4 MiB per operation using a page-aligned random buffer with a different offset in each page. It requests uncached I/O with `F_NOCACHE` and uses `F_FULLFSYNC` or, where unsupported, `fsync`.
- Each gauge shows the average for its phase, in decimal MB/s. The final write rate includes the flush.
- The app unlinks the file immediately when supported. Otherwise it retries deletion after closing it. Wait for completion or cancellation before ejecting a drive. A pending system I/O operation can delay cancellation.
- These results include the filesystem, connection and any controller or server caching. A network share measures the entire path to the server. Use a larger test size and compare multiple runs for more stable results.

### Build and test

With Xcode and Swift 6 installed, run the following from the project directory.

```sh
swift test -c release
./build.sh
open "dist/Drive Speed.app"
```

The build script generates the icon and ad hoc signs the app for local use. The package has no external dependencies. Open `Package.swift` in Xcode to edit the project.

## Releases

Bump `VERSION` (major.minor.patch), run `node web/revision.mjs` to stamp the web version and cache, and push to main to trigger [Release Drive Speed](.github/workflows/release.yml). The workflow runs Swift, Linux and browser tests, builds the Apple Silicon disk image and Homebrew archive plus Linux packages for x86-64 and ARM64, and publishes a [GitHub release](https://github.com/guerrerocarlos/drive-speed/releases/latest) with a changelog and SHA-256 checksums. Use the manual workflow to retry an unpublished version. Existing tags are skipped. For local packaging, run `./build.sh && Scripts/package-macos.sh`.

As soon as the release and its assets are public, start the shared tap update. It verifies the checksums and tests the formula and shortcut on a clean Mac before publishing.

```sh
gh workflow run releases.yml --repo guerrerocarlos/homebrew-tap -f project=drive-speed
```

Wait for the [tap workflow](https://github.com/guerrerocarlos/homebrew-tap/actions/workflows/releases.yml) to succeed. Before marking any release complete, confirm the version in [Formula/drive-speed.rb](https://github.com/guerrerocarlos/homebrew-tap/blob/main/Formula/drive-speed.rb) and [Casks/drive-speed-app.rb](https://github.com/guerrerocarlos/homebrew-tap/blob/main/Casks/drive-speed-app.rb) matches the latest stable GitHub release. If the update fails, fix the cause and rerun it.
