<p align="center">
  <img src="Assets/QuotaSurf.png" width="104" alt="">
</p>
<h1 align="center">QuotaSurf</h1>
<p align="center"><strong>See how much AI quota you have left and when it resets, right in your Mac’s menu bar.</strong></p>
<p align="center">Codex · Claude Code · OpenCode Go · Google Antigravity · Devin</p>

<p align="center">
  <a href="https://github.com/papaiatis/QuotaSurf/releases/latest/download/QuotaSurf.dmg"><img src="docs/download.svg" width="320" alt="Download QuotaSurf for macOS (.dmg)"></a>
  <br>
  <sub>macOS 14+ · Apple Silicon &amp; Intel · <a href="https://github.com/papaiatis/QuotaSurf/releases/latest">Release notes &amp; checksum</a></sub>
</p>

<p align="center"><a href="#get-started">Get started</a> · <a href="#supported-tools">Supported tools</a> · <a href="#make-it-yours">Settings</a> · <a href="#privacy">Privacy</a></p>

<p align="center">
  <img src="docs/dark.png" width="350" alt="Dark dashboard with quota dials for each provider, 12% weekly quota remaining and the next reset in 42 minutes">
  &nbsp;
  <img src="docs/compact.png" width="350" alt="Light dashboard showing the same sample quotas in compact rows">
</p>
<p align="center"><em>Dial and compact views with sample data.</em></p>

By default, the menu bar shows your lowest remaining percentage. Click the wave to see which limit it belongs to and which one resets next. Those can be different windows. In the example above, Claude’s five-hour window resets in 42 minutes, but its weekly allowance has more than a day to go.

## Get started

1. [Download the latest DMG](https://github.com/papaiatis/QuotaSurf/releases/latest/download/QuotaSurf.dmg), open it, and drag **QuotaSurf** to **Applications**.
2. Launch QuotaSurf and click the wave in your menu bar.
3. QuotaSurf detects [signed-in command-line tools](#supported-tools) automatically. Open **Settings → Providers** to choose which ones to track.

## Build from source

You'll need [Xcode](https://developer.apple.com/xcode/), [Rust with Cargo](https://rustup.rs/), and at least one signed-in [provider CLI](#supported-tools). The build script signs the app locally.

```sh
git clone https://github.com/papaiatis/QuotaSurf.git
cd QuotaSurf
./build.sh
open target/QuotaSurf.app
```

Look for the wave in your menu bar. QuotaSurf detects installed tools and checks them in parallel. To keep the app, quit it, drag **QuotaSurf.app** from the **target** folder to **Applications**, and reopen it there.

## Supported tools

Install the tools you use and run their sign-in commands in Terminal. QuotaSurf reads the subscription limits each CLI makes available for your account.

| Tool | Sign in | Quota windows |
| --- | --- | --- |
| [Codex](https://developers.openai.com/codex/cli/) | `codex login` | 5-hour, weekly |
| [Claude Code](https://code.claude.com/docs/en/quickstart) | `claude auth login` | 5-hour, weekly |
| [OpenCode Go](https://opencode.ai/docs/) | `opencode auth login` | 5-hour, weekly, monthly |
| [Google Antigravity](https://antigravity.google/docs/getting-started/) | `agy login` | 5-hour and weekly, by model group |
| [Devin](https://docs.devin.ai/cli) (formerly Windsurf) | `devin auth login` | Daily, weekly |

**Missing a provider?** Open **Settings → Providers → Scan for installed tools**, then turn it on. If a check fails, confirm that you can run the CLI in Terminal and that you're signed in to the right account. Some quota interfaces are experimental and may change between CLI versions.

## Make it yours

- **Pin a provider.** Right-click its row to track it in the menu bar, refresh it, or hide it.
- **Set alerts.** In **Settings → Alerts**, choose a low-quota threshold, get notified when quota returns, or mute individual providers.
- **Choose a layout.** Switch between dials and compact rows. Hover over a countdown for the local reset time.
- **Control refreshes.** The default is every 10 minutes. Change it in **Settings → General** or press **⌘R** with the dashboard open. Manual mode checks alerts when you refresh.
- **Share a snapshot.** Click the share button, review the card, and choose **Copy image**. You decide where to paste it.

## Privacy

QuotaSurf runs the installed CLIs using their existing sign-ins. Those tools contact their respective providers. QuotaSurf stores settings and recent quota snapshots locally and has no analytics service. The share card includes provider and model group names, quota windows, percentages, and the date.

## Development

The native SwiftUI and AppKit interface calls a Rust helper that normalizes each provider’s output. To test the helper or inspect one provider directly, run these commands after building.

```sh
cargo test --locked
target/QuotaSurf.app/Contents/MacOS/collector Claude
```

### Add a provider

1. Add an entry to `Provider.all` in `Providers.swift` with the names, sign-in command, guide link, and desktop app ID.
2. Add a module to `src/providers/` with the command, reader, parser, and tests, and list it in the same position in `PROVIDERS` in `mod.rs`. For a CLI that prints one JSON document, copy `opencode.rs`.
3. If the provider has a new kind of quota window, add it to `Window` in both languages.
4. Add the tool to [Supported tools](#supported-tools).

`cargo test` fails if the two lists don’t match.

### Universal build

For a universal build on Apple Silicon, add the Intel target and build both architectures.

```sh
rustup target add x86_64-apple-darwin
UNIVERSAL=1 ./build.sh
```
