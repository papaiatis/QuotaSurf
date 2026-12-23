<p align="center">
  <img src="Assets/QuotaSurf.png" width="104" alt="">
</p>
<h1 align="center">QuotaSurf</h1>
<p align="center"><strong>See how much AI quota you have left and when it resets, right in your Mac’s menu bar.</strong></p>
<p align="center">Claude Code · Codex · Antigravity · <a href="#supported-tools">and more</a></p>

<p align="center">
  <a href="https://ko-fi.com/papaiatis"><img src="docs/support.svg" width="480" alt="Free for everyone. Your support keeps it that way. Buy me a coffee on Ko-fi"></a>
</p>

<p align="center"><a href="#get-started">Get started</a> · <a href="#supported-tools">Supported tools</a> · <a href="#make-it-yours">Settings</a> · <a href="#privacy">Privacy</a></p>

<p align="center">
  <img src="docs/demo.gif" width="400" alt="Demo: a click on the wave in the menu bar opens the dashboard, then the compact view and the share card">
</p>
<p align="center"><em>Shown with sample data.</em></p>

<p align="center">
  <a href="https://github.com/papaiatis/QuotaSurf/releases/latest/download/QuotaSurf.dmg"><img src="docs/download.svg" width="320" alt="Download QuotaSurf for macOS (.dmg)"></a>
  <br>
  <sub>macOS 14+ · Apple Silicon &amp; Intel · <a href="https://github.com/papaiatis/QuotaSurf/releases/latest">Release notes &amp; checksum</a></sub>
</p>

By default, the menu bar shows your lowest remaining percentage. Click the wave to see which limit it belongs to and which one resets next. Those can be different windows. In the example above, Claude’s five-hour window resets in 42 minutes, but its weekly allowance has more than a day to go.

## Get started

1. [Download the latest DMG](https://github.com/papaiatis/QuotaSurf/releases/latest/download/QuotaSurf.dmg), open it, and drag **QuotaSurf** to **Applications**. Or install it with [Homebrew](https://brew.sh):

   ```sh
   brew install --cask papaiatis/tap/quotasurf
   ```

2. Launch QuotaSurf and click the wave in your menu bar.
3. QuotaSurf detects [signed-in command-line tools](#supported-tools) automatically. Open **Settings → Providers** to choose which ones to track.

## Supported tools

Install the tools you use and run their sign-in commands in Terminal. QuotaSurf reads the subscription limits each CLI makes available for your account.

| Tool | Sign in | Quota windows |
| --- | --- | --- |
| [Codex](https://developers.openai.com/codex/cli/) | `codex login` | 5-hour, weekly |
| [Claude Code](https://code.claude.com/docs/en/quickstart) | `claude auth login` | 5-hour, weekly |
| [OpenCode Go](https://opencode.ai/docs/) | `opencode auth login` | 5-hour, weekly, monthly |
| [Google Antigravity](https://antigravity.google/docs/getting-started/) | `agy login` | 5-hour and weekly, by model group |
| [Devin](https://docs.devin.ai/cli) (formerly Windsurf) | `devin auth login` | Daily, weekly |

**Missing a provider?** Open **Settings → Providers → Scan for installed tools**, then turn it on. QuotaSurf searches common install folders and the `PATH` of your login shell, so it also finds tools from version managers such as nvm, fnm, mise and asdf. If it still misses one, click **Choose location…** next to the provider and select the folder that contains the tool. If a check fails, confirm that you can run the CLI in Terminal and that you're signed in to the right account. Some quota interfaces are experimental and may change between CLI versions. Devin has no quota command, so QuotaSurf reads its `/usage` screen in the background. That check takes a few seconds longer.

## Make it yours

- **Pin a provider.** Right-click its row to track it in the menu bar, refresh it, or hide it.
- **Set alerts.** In **Settings → Alerts**, choose a low-quota threshold, get notified when quota returns, or mute individual providers.
- **Use the menu bar icon.** Click the wave to open the dashboard, or right-click it for **Show QuotaSurf** and **Quit**.
- **Choose a layout.** Switch between dials and compact rows. Hover over a countdown for the local reset time.
- **Control refreshes.** The default is every 10 minutes. Change it in **Settings → General** or press **⌘R** with the dashboard open. Manual mode checks alerts when you refresh.
- **Stay up to date.** When a new version is available, click **Update to …** at the bottom of the dashboard. QuotaSurf downloads it, checks its signature, and restarts.
- **Share a snapshot.** Click the share button, review the card, and choose **Copy image**. You decide where to paste it.

<p align="center">
  <img src="docs/dark.png" width="350" alt="Dark dashboard with quota dials for each provider, 12% weekly quota remaining and the next reset in 42 minutes">
  &nbsp;
  <img src="docs/compact.png" width="350" alt="Light dashboard showing the same sample quotas in compact rows">
</p>
<p align="center"><em>Dial and compact views with sample data.</em></p>

## Privacy

QuotaSurf runs the installed CLIs using their existing sign-ins. To find them, it may start your login shell and read its `PATH`. Those tools contact their respective providers. QuotaSurf stores settings and recent quota snapshots locally and has no analytics service. Once a day and at launch, the app asks GitHub for new versions. GitHub sees your IP address and the app version, but no quota data. You can turn this off in **Settings → General**. The share card includes provider and model group names, quota windows, percentages, and the date.

## Contributing

Want to build QuotaSurf or add a provider? See [CONTRIBUTING.md](CONTRIBUTING.md).

## License

QuotaSurf is source available under the [MIT License with the Commons Clause](LICENSE). You can use it at home or at work, change it, and share it. You can’t sell it, or sell a product or service whose value comes mostly from it.

The app includes open source libraries. Their license notices are in **QuotaSurf.app/Contents/Resources**.

QuotaSurf is an independent project. It isn’t affiliated with or endorsed by the companies whose tools it supports.
