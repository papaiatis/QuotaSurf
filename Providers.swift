import Foundation

/// To add a provider, add an entry here and the matching entry in `src/providers.rs`.
/// `cargo test` checks that the `id` and `binary` values agree, so keep each on its own line.
struct Provider: Identifiable, Hashable {
  /// Name shown in the app. It is also the key for saved settings and cached quotas,
  /// so changing it resets them.
  let id: String
  /// Plan name shown in the dashboard row, if it differs from `id`.
  var plan: String?
  let binary: String
  let signIn: String
  let guide: String
  /// Desktop app that supplies the icon.
  let bundleID: String

  static let all = [
    Provider(
      id: "Codex",
      binary: "codex",
      signIn: "codex login",
      guide: "https://developers.openai.com/codex/cli/",
      bundleID: "com.openai.codex"),
    Provider(
      id: "Claude",
      binary: "claude",
      signIn: "claude auth login",
      guide: "https://code.claude.com/docs/en/quickstart",
      bundleID: "com.anthropic.claudefordesktop"),
    Provider(
      id: "OpenCode",
      plan: "OpenCode Go",
      binary: "opencode",
      signIn: "opencode auth login",
      guide: "https://opencode.ai/docs/",
      bundleID: "ai.opencode.desktop"),
    Provider(
      id: "Antigravity",
      binary: "agy",
      signIn: "agy login",
      guide: "https://antigravity.google/docs/getting-started/",
      bundleID: "com.google.antigravity"),
  ]

  /// Path of the installed CLI. Apps opened from Finder get a minimal PATH,
  /// so common install folders are searched first.
  var executable: String? {
    let home = FileManager.default.homeDirectoryForCurrentUser.path
    let dirs =
      [
        "/opt/homebrew/bin", "/usr/local/bin", home + "/.local/bin", home + "/.opencode/bin",
        home + "/.npm-global/bin", home + "/.bun/bin", home + "/.volta/bin", home + "/Library/pnpm",
        home + "/.cargo/bin",
      ] + (ProcessInfo.processInfo.environment["PATH"] ?? "").components(separatedBy: ":")
    return dirs.filter { $0.hasPrefix("/") }.map { $0 + "/" + binary }.first {
      FileManager.default.isExecutableFile(atPath: $0)
    }
  }
  static var installed: [Provider] { all.filter { $0.executable != nil } }
}
