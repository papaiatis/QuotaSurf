import SwiftUI
import UserNotifications

let automatic = "Lowest remaining"
let defaults = UserDefaults.standard
struct Meter: Codable {
  let group: String
  let window: Window
  let left: Double
  let reset: Double?
  var percent: String {
    if left > 99.49 && left < 100 { return ">99%" }
    if left > 0 && left < 0.1 { return "<0.1%" }
    return String(format: left < 10 && left != 0 ? "%.1f%%" : "%.0f%%", left)
  }
  var resetLabel: String {
    guard let reset else { return "—" }
    let date = Date(timeIntervalSince1970: reset)
    if date <= Date() { return "Refresh due" }
    let clock = date.formatted(date: .omitted, time: .shortened)
    if Calendar.current.isDateInToday(date) { return clock }
    return date.formatted(.dateTime.month(.abbreviated).day()) + " · " + clock
  }
}
struct ResultSet: Decodable {
  var rows: [Meter]?
  var error: String?
}
func query(_ provider: Provider, path: String, folders: [String]) -> ResultSet {
  let task = Process()
  task.executableURL = Bundle.main.executableURL!.deletingLastPathComponent()
    .appendingPathComponent("collector")
  task.arguments = [provider.id, path]
  // CLIs from version managers may need other programs from the same PATH, such as node.
  task.environment = ProcessInfo.processInfo.environment.merging([
    "PATH": folders.joined(separator: ":")
  ]) { $1 }
  let pipe = Pipe()
  task.standardOutput = pipe
  do {
    try task.run()
    let bytes = pipe.fileHandleForReading.readDataToEndOfFile()
    task.waitUntilExit()
    return try JSONDecoder().decode(ResultSet.self, from: bytes)
  } catch { return ResultSet(error: "Couldn’t read usage") }
}
extension Meter {
  var countdown: String {
    guard let reset else { return "—" }
    let minutes = Int(ceil((reset - Date().timeIntervalSince1970) / 60))
    if minutes <= 0 { return "Due now" }
    if minutes >= 1440 { return "\(minutes/1440)d \(minutes%1440/60)h" }
    if minutes >= 60 { return "\(minutes/60)h \(minutes%60)m" }
    return "\(minutes)m"
  }
}

extension Meter {
  var expired: Bool {
    if let reset { return reset <= Date().timeIntervalSince1970 }
    return false
  }
  var shortGroup: String {
    group.replacingOccurrences(of: " and GPT models", with: " + GPT").replacingOccurrences(
      of: " Models", with: "")
  }
  var timeOfDay: String {
    guard let reset else { return "—" }
    let date = Date(timeIntervalSince1970: reset)
    if Calendar.current.isDateInToday(date) {
      return date.formatted(date: .omitted, time: .shortened)
    }
    return date.formatted(.dateTime.month(.abbreviated).day())
  }
}
struct Snapshot: Codable {
  let rows: [Meter]
  let date: Date
}
@MainActor final class Store: ObservableObject {
  @Published var installed = Provider.installed
  @Published var results = [String: ResultSet]()
  @Published var stamps = [String: Date]()
  @Published var busy = Set<String>()
  @Published var updated: Date?
  @Published var denied = false
  @Published var bannersDisabled = false
  @Published var testStatus = ""
  @Published var enabled = [Provider]()
  @Published var scanning = false
  @Published var interval = defaults.integer(forKey: "minutes") {
    didSet {
      defaults.set(interval, forKey: "minutes")
      schedule()
    }
  }
  @Published var threshold = defaults.integer(forKey: "threshold") {
    didSet {
      defaults.set(threshold, forKey: "threshold")
      checkAll()
    }
  }
  @Published var alerts = defaults.bool(forKey: "alerts") {
    didSet {
      defaults.set(alerts, forKey: "alerts")
      if alerts || resetAlerts { authorize() }
    }
  }
  @Published var resetAlerts = defaults.bool(forKey: "resetAlerts") {
    didSet {
      defaults.set(resetAlerts, forKey: "resetAlerts")
      if resetAlerts || alerts { authorize() }
    }
  }
  @Published var pinned = defaults.string(forKey: "pin") ?? automatic {
    didSet {
      defaults.set(pinned, forKey: "pin")
      updateIcon()
    }
  }
  @Published var display = defaults.string(forKey: "display") ?? "Percent" {
    didSet {
      defaults.set(display, forKey: "display")
      updateIcon()
    }
  }
  @Published var theme = defaults.string(forKey: "theme") ?? "System" {
    didSet {
      defaults.set(theme, forKey: "theme")
      applyTheme()
    }
  }
  @Published var compact = defaults.bool(forKey: "compact") {
    didSet {
      defaults.set(compact, forKey: "compact")
      resize?()
    }
  }
  @Published var section = "General"
  @Published var settings = false { didSet { resize?() } }
  @Published var mutedProviders = Set(defaults.stringArray(forKey: "mutedProviders") ?? []) {
    didSet {
      defaults.set(Array(mutedProviders), forKey: "mutedProviders")
      checkAll()
    }
  }
  /// Natural height of the dashboard's quota list.
  @Published var listHeight: CGFloat = 0 {
    didSet {
      // Resizing during layout is not allowed, so wait for it to finish.
      if listHeight != oldValue { Task { resize?() } }
    }
  }
  var resize: (() -> Void)?
  var show: (() -> Void)?
  var timer: Timer?
  var expiry: Timer?
  weak var button: NSStatusBarButton?
  var pending = Set<String>()
  var failures = [String: Int]()
  var retryAfter = [String: Date]()
  var permission = false
  var incoming: [(String, Meter)] {
    enabled.map(\.id).flatMap { name -> [(String, Meter)] in
      guard results[name]?.error == nil else { return [] }
      return (results[name]?.rows ?? []).filter { !$0.expired }.map { (name, $0) }
    }
  }
  func applyTheme() {
    NSApp.appearance =
      theme == "System" ? nil : NSAppearance(named: theme == "Dark" ? .darkAqua : .aqua)
  }
  init() {
    enabled = Provider.all.filter(wanted)
    if !enabled.contains(where: { $0.id == pinned }) { pinned = automatic }
    for name in enabled.map(\.id) {
      guard let data = defaults.data(forKey: "cache" + name),
        let cache = try? JSONDecoder().decode(Snapshot.self, from: data),
        (0...3600).contains(-cache.date.timeIntervalSinceNow)
      else {
        defaults.removeObject(forKey: "cache" + name)
        continue
      }
      results[name] = ResultSet(rows: cache.rows, error: "Cached")
      stamps[name] = cache.date
    }
  }
  /// The user's choice, or whether the CLI is installed if there is none yet.
  private func wanted(_ provider: Provider) -> Bool {
    let key = "hide" + provider.id
    if defaults.object(forKey: key) != nil { return !defaults.bool(forKey: key) }
    return provider.executable != nil
  }
  /// Searches again with the login shell's PATH, and checks the tools that this finds.
  func scan() async {
    guard !scanning else { return }
    scanning = true
    await CLISearch.readShellPath()
    scanning = false
    updateInstalled()
  }
  func updateInstalled() {
    let known = installed
    installed = Provider.installed
    enabled = Provider.all.filter { enabled.contains($0) || wanted($0) }
    for provider in enabled where !known.contains(provider) { fetch(provider) }
    resize?()
  }
  /// Uses the CLI at `path`, or the automatic search if it is nil.
  func choose(_ provider: Provider, path: String?) {
    provider.chosenPath = path
    installed = Provider.installed
    toggle(provider, path != nil || enabled.contains(provider))
  }
  func schedule() {
    retryAfter.removeAll()
    timer?.invalidate()
    guard interval > 0 else {
      scheduleExpiry()
      return
    }
    timer = Timer.scheduledTimer(withTimeInterval: Double(interval * 60), repeats: true) {
      [weak self] _ in
      Task { @MainActor in self?.refresh(force: false) }
    }
    timer?.tolerance = 15
    scheduleExpiry()
  }
  func scheduleExpiry() {
    expiry?.invalidate()
    let times = incoming.compactMap { $0.1.reset }
    guard let next = times.min() else { return }
    expiry = Timer.scheduledTimer(
      withTimeInterval: max(1, next - Date().timeIntervalSince1970 + 2), repeats: false
    ) { [weak self] _ in
      Task { @MainActor in
        guard let self else { return }
        self.updateIcon()
        if self.interval > 0 {
          for provider in self.enabled
          where self.results[provider.id]?.rows?.contains(where: { $0.expired }) == true {
            self.fetch(provider)
          }
        }
        self.scheduleExpiry()
      }
    }
  }
  func toggle(_ provider: Provider, _ on: Bool) {
    let name = provider.id
    defaults.set(!on, forKey: "hide" + name)
    enabled = Provider.all.filter { $0 == provider ? on : enabled.contains($0) }
    results[name] = nil
    stamps[name] = nil
    defaults.removeObject(forKey: "cache" + name)
    updated = stamps.values.max()
    retryAfter[name] = nil
    failures[name] = nil
    if !on && pinned == name { pinned = automatic }
    if on { fetch(provider) }
    scheduleExpiry()
    updateIcon()
    resize?()
  }
  func refresh(force: Bool = true) {
    for provider in enabled {
      if !force && (retryAfter[provider.id] ?? .distantPast) > Date() { continue }
      fetch(provider)
    }
  }
  func wake() {
    updateIcon()
    guard interval > 0 else { return }
    for provider in enabled {
      let name = provider.id
      guard (retryAfter[name] ?? .distantPast) <= Date() else { continue }
      if -(stamps[name] ?? .distantPast).timeIntervalSinceNow >= Double(interval * 60)
        || results[name]?.rows?.contains(where: { $0.expired }) == true
      {
        fetch(provider)
      }
    }
  }
  func fetch(_ provider: Provider) {
    let name = provider.id
    guard enabled.contains(provider), busy.insert(name).inserted else { return }
    let path = provider.executable
    let folders = CLISearch.folders
    Task {
      let value = await Task.detached(priority: .utility) {
        if let path { return query(provider, path: path, folders: folders) }
        return ResultSet(error: "Install the " + provider.binary + " CLI")
      }.value
      busy.remove(name)
      guard enabled.contains(provider) else { return }
      if let rows = value.rows {
        let previous = results[name]?.rows ?? []
        results[name] = value
        stamps[name] = Date()
        failures[name] = nil
        retryAfter[name] = nil
        defaults.set(
          try? JSONEncoder().encode(Snapshot(rows: rows, date: Date())), forKey: "cache" + name)
        if alerts || resetAlerts { await syncPermission(prompt: false) }
        check(name, previous: previous, isFetch: true)
      } else {
        failures[name, default: 0] += 1
        let delay = min(3600, Double(interval * 60) * pow(2, Double(min(4, failures[name] ?? 1))))
        retryAfter[name] = Date().addingTimeInterval(delay)
        let recent = -(stamps[name] ?? .distantPast).timeIntervalSinceNow < 3600
        if !recent {
          stamps[name] = nil
          defaults.removeObject(forKey: "cache" + name)
        }
        results[name] = ResultSet(
          rows: recent ? results[name]?.rows : nil, error: value.error ?? "Unavailable")
      }
      updated = stamps.values.max()
      scheduleExpiry()
      updateIcon()
      resize?()
    }
  }
  func updateIcon() {
    let values = incoming.filter { pinned == automatic || pinned == $0.0 }
    let low = values.min { $0.1.left < $1.1.left }
    let missing = enabled.map(\.id).contains {
      results[$0]?.error != nil || results[$0]?.rows?.contains(where: { $0.expired }) == true
    }
    var text = low?.1.percent ?? (busy.isEmpty ? "—" : "…")
    if display == "Provider + %", let (name, row) = low { text = name + " " + row.percent }
    if display == "Icon only" { text = "" }
    if missing && busy.isEmpty { text += " !" }
    button?.title = text.isEmpty ? "" : " " + text
    button?.toolTip =
      values.map { "\($0.0) \($0.1.shortGroup) · \($0.1.window.rawValue) · \($0.1.percent) left" }
      .joined(
        separator: "\n"
      ).nonempty ?? "QuotaSurf"
  }
  func authorize() {
    Task {
      await syncPermission(prompt: true)
      checkAll()
    }
  }
  func refreshPermission() {
    Task { await syncPermission(prompt: false) }
  }
  func syncPermission(prompt: Bool) async {
    let center = UNUserNotificationCenter.current()
    var settings = await center.notificationSettings()
    if settings.authorizationStatus == .notDetermined && prompt {
      _ = try? await center.requestAuthorization(options: [.alert, .sound])
      settings = await center.notificationSettings()
    }
    let allowed =
      settings.authorizationStatus == .authorized || settings.authorizationStatus == .provisional
    permission = allowed
    bannersDisabled = allowed && settings.alertSetting == .disabled
    denied = settings.authorizationStatus == .denied || bannersDisabled
  }
  func sendTestNotification() {
    testStatus = "Sending…"
    Task {
      await syncPermission(prompt: true)
      if !permission {
        testStatus = "Notifications are off in System Settings."
        return
      }
      if bannersDisabled {
        testStatus = "Enable Banners or Alerts in System Settings."
        return
      }
      let content = UNMutableNotificationContent()
      content.title = "QuotaSurf"
      content.body = "Notifications are working."
      if !defaults.bool(forKey: "silent") { content.sound = .default }
      do {
        try await UNUserNotificationCenter.current().add(
          UNNotificationRequest(
            identifier: "test-" + UUID().uuidString, content: content, trigger: nil))
        testStatus = "Test notification sent."
      } catch {
        denied = true
        testStatus = "Couldn’t send notification: " + error.localizedDescription
      }
    }
  }
  func checkAll() {
    for provider in enabled { check(provider.id, previous: [], isFetch: false) }
    updateIcon()
  }
  func check(_ name: String, previous: [Meter], isFetch: Bool) {
    guard results[name]?.error == nil else { return }
    for row in results[name]?.rows ?? [] where !row.expired {
      let id = [name, row.group, row.window.rawValue].joined(separator: "-")
      let old = previous.first { $0.group == row.group && $0.window == row.window }
      let lowKey = "low-" + id
      let emptyKey = "empty-" + id
      let wasLow = defaults.bool(forKey: lowKey) || defaults.bool(forKey: emptyKey)
      let windowAdvanced: Bool = {
        guard let oldReset = old?.reset, let newReset = row.reset else { return false }
        return newReset > oldReset + 60
      }()
      let renewedFromPrevious =
        old != nil && (old!.expired || windowAdvanced) && row.left > old!.left
      let renewedFromLow =
        wasLow && row.left > Double(threshold) && (old == nil || row.left > old!.left)
      let renewed = isFetch && (renewedFromPrevious || renewedFromLow)
      if row.left > 0 { defaults.removeObject(forKey: emptyKey) }
      if row.left > Double(threshold) || renewed || windowAdvanced {
        defaults.removeObject(forKey: lowKey)
        defaults.removeObject(forKey: emptyKey)
      }
      guard permission, !mutedProviders.contains(name) else { continue }
      let detail = row.group.isEmpty ? name : name + " · " + row.shortGroup
      if renewed, resetAlerts {
        notify(
          "reset-" + id, title: detail + " · " + row.window.rawValue + " reset",
          body: row.percent + " available again")
      }
      if alerts, row.left <= 0, !defaults.bool(forKey: emptyKey) {
        notify(
          emptyKey, title: detail + " · " + row.window.rawValue + " · 0% left",
          body: row.reset == nil ? "Quota exhausted" : "Quota exhausted · Resets " + row.resetLabel,
          alsoMark: [lowKey])
      } else if alerts, row.left > 0, row.left <= Double(threshold), !defaults.bool(forKey: lowKey)
      {
        notify(
          lowKey, title: detail + " · " + row.window.rawValue + " · " + row.percent + " left",
          body: row.reset == nil ? "Low quota" : "Resets " + row.resetLabel)
      }
    }
  }
  func notify(_ key: String, title: String, body: String, alsoMark: [String] = []) {
    guard pending.insert(key).inserted else { return }
    let content = UNMutableNotificationContent()
    content.title = title
    content.body = body
    if !defaults.bool(forKey: "silent") { content.sound = .default }
    Task {
      defer { pending.remove(key) }
      do {
        try await UNUserNotificationCenter.current().add(
          UNNotificationRequest(
            identifier: key + "-" + UUID().uuidString, content: content, trigger: nil))
        if key.hasPrefix("low-") || key.hasPrefix("empty-") {
          defaults.set(true, forKey: key)
        }
        for extra in alsoMark { defaults.set(true, forKey: extra) }
      } catch { denied = true }
    }
  }
}
extension String {
  var nonempty: String? { isEmpty ? nil : self }
}
