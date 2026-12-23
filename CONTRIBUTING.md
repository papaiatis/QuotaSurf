# Contributing to QuotaSurf

## Build from source

You'll need [Xcode](https://developer.apple.com/xcode/), [Rust with Cargo](https://rustup.rs/), and at least one signed-in [provider CLI](README.md#supported-tools). The build script signs the app locally.

```sh
git clone https://github.com/papaiatis/QuotaSurf.git
cd QuotaSurf
./build.sh
open target/QuotaSurf.app
```

Look for the wave in your menu bar. QuotaSurf detects installed tools and checks them in parallel. To keep the app, quit it, drag **QuotaSurf.app** from the **target** folder to **Applications**, and reopen it there.

### Universal build

For a universal build on Apple Silicon, add the Intel target and build both architectures.

```sh
rustup target add x86_64-apple-darwin
UNIVERSAL=1 ./build.sh
```

## Run the checks

```sh
scripts/check.sh
```

This runs the Rust tests and lints, the Swift format and type checks, and a check that `build.sh` lists every Swift file. To run it before every push, turn on the Git hook once for each clone:

```sh
git config core.hooksPath .githooks
```

## Test the helper

The native SwiftUI and AppKit interface calls a Rust helper that normalizes each provider’s output. To test the helper or inspect one provider directly, run these commands after building.

```sh
cargo test --locked
target/QuotaSurf.app/Contents/MacOS/collector Claude
```

## Add a provider

1. Add an entry to `Provider.all` in `Providers.swift` with the names, sign-in command, guide link, and desktop app ID.
2. Add a module to `src/providers/` with the command, reader, parser, and tests, and list it in the same position in `PROVIDERS` in `mod.rs`. For a CLI that prints one JSON document, copy `opencode.rs`.
3. If the provider has a new kind of quota window, add it to `Window` in both languages.
4. Add the tool to [Supported tools](README.md#supported-tools).

`cargo test` fails if the two lists don’t match.

## Make a release

You'll need a Developer ID Application certificate, notary credentials and the private update key.

- Store the notary credentials once with `xcrun notarytool store-credentials QuotaSurf`.
- The update key is in the login keychain, under the account name `QuotaSurf`. Its public half is `update_key` in `build.sh`. Keep a backup of the private key: without it, installed apps refuse new updates.

1. Raise `version` and `build` in `build.sh`, and commit. Sparkle compares the `build` numbers, so `build` must always go up.
2. Write the release notes in `target/release-notes.md`. The app shows them in the update window.
3. Run `scripts/release.sh`. It runs the checks, then builds, signs, notarizes and packages everything in `target/dist`.
4. Publish with the `gh release create` command that the script prints. It uploads the disk image and `appcast.xml`, the update feed. Installed apps read the feed of the latest release, so every release needs both files.
5. Update `version` and `sha256` in [`Casks/quotasurf.rb`](https://github.com/papaiatis/homebrew-tap/blob/main/Casks/quotasurf.rb) of the Homebrew tap. The script prints both values. Until then, Homebrew installs the previous version, which then offers the update.

`scripts/release.sh --dry-run` does the same without notarization.

`scripts/sparkle.sh` pins the [Sparkle](https://sparkle-project.org) version and its checksum.
