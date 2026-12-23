import Foundation

/// Finds the folders that may contain provider CLIs. Apps opened from Finder get a minimal PATH,
/// so this adds common install folders and the PATH of the user's login shell, which includes
/// version managers such as nvm, fnm, mise and asdf.
@MainActor enum CLISearch {
  private static let common: [String] = {
    let home = FileManager.default.homeDirectoryForCurrentUser.path
    return [
      "/opt/homebrew/bin", "/usr/local/bin", home + "/.local/bin", home + "/.opencode/bin",
      home + "/.npm-global/bin", home + "/.bun/bin", home + "/.volta/bin", home + "/Library/pnpm",
      home + "/.cargo/bin",
    ]
  }()
  /// Saved so that the next launch finds the same tools before the shell has answered.
  private static var shell = defaults.stringArray(forKey: "shellPath") ?? []

  static var folders: [String] {
    let inherited = (ProcessInfo.processInfo.environment["PATH"] ?? "").components(
      separatedBy: ":")
    return (common + shell + inherited).filter { $0.hasPrefix("/") }
  }

  /// Whether a program is at `path`. A folder does not count, although it has the same permission.
  nonisolated static func isProgram(_ path: String) -> Bool {
    var folder: ObjCBool = false
    return FileManager.default.fileExists(atPath: path, isDirectory: &folder) && !folder.boolValue
      && FileManager.default.isExecutableFile(atPath: path)
  }

  /// Asks the login shell for its PATH. Keeps the previous one if the shell does not answer.
  static func readShellPath() async {
    guard let path = await shellPath() else { return }
    shell = path.components(separatedBy: ":")
    defaults.set(shell, forKey: "shellPath")
  }

  nonisolated static func shellPath(timeout: Duration = .seconds(8)) async -> String? {
    guard let user = getpwuid(getuid()), let shell = user.pointee.pw_shell else { return nil }
    // A file, not a pipe: programs that the shell profile leaves running would keep a pipe open.
    let output = FileManager.default.temporaryDirectory.appendingPathComponent(
      "quotasurf-path-" + UUID().uuidString)
    FileManager.default.createFile(atPath: output.path, contents: nil)
    defer { try? FileManager.default.removeItem(at: output) }
    guard let handle = try? FileHandle(forWritingTo: output) else { return nil }
    // Profiles can print text of their own, so the value is placed between two markers.
    let marker = "__QUOTASURF_PATH__"
    let task = Process()
    task.executableURL = URL(fileURLWithPath: String(cString: shell))
    // Version managers are often set up in files that only interactive shells read.
    task.arguments = ["-l", "-i", "-c", "echo \(marker); /usr/bin/printenv PATH; echo \(marker)"]
    task.standardInput = FileHandle.nullDevice
    task.standardOutput = handle
    task.standardError = FileHandle.nullDevice
    guard (try? task.run()) != nil else { return nil }
    let deadline = ContinuousClock.now + timeout
    while task.isRunning && ContinuousClock.now < deadline {
      try? await Task.sleep(for: .milliseconds(50))
    }
    // Interactive shells ignore SIGTERM.
    if task.isRunning { kill(task.processIdentifier, SIGKILL) }
    guard let text = try? String(contentsOf: output, encoding: .utf8) else { return nil }
    let parts = text.components(separatedBy: marker)
    guard parts.count >= 3 else { return nil }
    let path = parts[1].trimmingCharacters(in: .whitespacesAndNewlines)
    return path.isEmpty ? nil : path
  }
}
