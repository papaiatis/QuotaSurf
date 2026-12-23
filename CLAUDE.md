# CLAUDE.md

This file provides guidance to AI coding agents, such as Claude Code, Codex and Devin, when working with code in this repository. `AGENTS.md` is a symlink to this file.

QuotaSurf is a macOS 14+ menu bar app that shows the remaining quota of AI coding tools. It runs each tool's installed CLI with its existing sign-in.

## Commands

```sh
./build.sh                                   # build and sign target/QuotaSurf.app (ad-hoc signature)
UNIVERSAL=1 ./build.sh                       # arm64 + x86_64, needs the x86_64-apple-darwin Rust target
SIGN_IDENTITY="Developer ID Application: …" ./build.sh

scripts/check.sh                             # every test and static check, also the pre-push hook
scripts/release.sh --dry-run                 # universal signed DMG without notarization

cargo test --locked                          # all tests
cargo test --locked providers::devin         # one module
cargo test --locked reset_time_does_not_drift # one test

cargo clippy --locked --all-targets
cargo fmt
swift format -i *.swift
swiftc -typecheck -F "$(scripts/sparkle.sh)" -parse-as-library *.swift  # fast Swift check without a build

# Query one provider. Without the path, the binary is looked up in PATH.
target/QuotaSurf.app/Contents/MacOS/collector Claude [/path/to/claude]
```

There is no Xcode project or Swift package. `build.sh` calls `swiftc` directly, so **a new Swift file must be added to `sources` in `build.sh`**. It also generates `Info.plist`. The app version and build number are the variables at its top.

There is no CI. `.githooks/pre-push` runs the checks after `git config core.hooksPath .githooks`.

There are no Swift tests. Only the Rust helper is tested.

## Architecture

Two executables ship in the app bundle:

- **`QuotaSurf`** (Swift, repository root): UI, settings, scheduling, cache and notifications.
- **`collector`** (Rust, `src/`; the crate is named `ai-usage-widget`): one short run per provider check. It prints one JSON object, `{"rows":[{group,window,left,reset}]}` or `{"error":"…"}`. `left` is percent remaining and `reset` is Unix seconds or null. Error text is shown to the user as is.

Flow: `Store.fetch` (`Usage.swift`) → `query` runs `collector <provider id> <CLI path>` → `src/main.rs` finds the provider → its `fetch` runs the CLI through `Cli` (`src/cli.rs`: PATH, 22 s timeout, kill) → rows return to `Store.results`.

`Store` is the single source of UI state. Its dictionaries are keyed by provider ID. `Panel` (`Widget.swift`) is the dashboard, `Preferences.swift` the settings, `Share.swift` the image card, and `AppDelegate` (`Widget.swift`) owns the status item and window.

### Providers are defined twice

`Provider.all` in `Providers.swift` holds the app side (name, binary, sign-in command, guide, icon bundle ID). `PROVIDERS` in `src/providers/mod.rs` lists the collector side, one module per provider. The `Window` enums exist in both languages too. A Rust test reads `Providers.swift` as text and fails if IDs, binaries, windows or their order differ, so keep each `id:`, `binary:` and `case` on its own line there. `CONTRIBUTING.md` lists the steps to add a provider.

- `src/main.rs` and `src/cli.rs` stay free of provider-specific code. Launch, protocol and parsing belong in the provider's module.
- A provider's `id` is also its display name and its `UserDefaults` key (`hide<id>`, `cache<id>`, pin, mutes, alert flags). Renaming it loses the user's settings.
- `Window.place` decides where the dashboard shows a quota window: first dial, weekly dial or caption.

### Behavior that is easy to break

- **Reset times must be stable between checks.** `Store.check` treats a reset that moves forward by more than 60 s as a new window and clears the low-quota flag, which repeats alerts. If a CLI gives only a relative or rounded time, normalize it in the provider module.
- **Devin** has no machine-readable quota command. `src/providers/devin.rs` runs its terminal UI in a pseudo-terminal and reads the `/usage` screen. It uses a temporary config so that the user's MCP servers do not start, and types nothing until the normal prompt appears, because Return on the sign-in menu opens a browser.
- **Updates** (`Updater.swift`) use Sparkle, which `scripts/sparkle.sh` downloads and `build.sh` embeds without its XPC services. A scheduled check only shows a button in the footer. Sparkle's window opens on a click. Do not change `update_key` or the feed URL: installed apps depend on both. Ad-hoc builds have no hardened runtime, because it would refuse to load the framework.
- **The window height follows the content.** The quota list reports its height to `Store.listHeight`, and `AppDelegate.position` adds the fixed heights from `Panel.chrome`. The dashboard has no scroll view; the list scales down if the screen is too short.
- **The CLI search** (`CLISearch.swift`) exists because apps opened from Finder get a minimal PATH. It uses common install folders, then the PATH of the login shell, which is saved in `shellPath`. A location that the user chose (`path<id>`) comes first. The shell is interactive, so it can print text, wait or ignore SIGTERM; keep the markers, the output file and the SIGKILL timeout. The collector gets the same PATH because npm CLIs need `node`.
- QuotaSurf does not read provider credentials and has no analytics. The README promises this to users.
