import SwiftUI
import UserNotifications

struct ProviderIcon: View {
  let provider: Provider
  static let icons: [String: NSImage] = Dictionary(
    uniqueKeysWithValues: Provider.all.compactMap { provider in
      NSWorkspace.shared.urlForApplication(withBundleIdentifier: provider.bundleID).map {
        (provider.id, NSWorkspace.shared.icon(forFile: $0.path))
      }
    })
  @ViewBuilder var body: some View {
    if let icon = Self.icons[provider.id] {
      Image(nsImage: icon).resizable().interpolation(.high).frame(width: 40, height: 40)
    } else {
      Text(String(provider.id.prefix(2))).font(.title2.bold()).frame(width: 40, height: 40)
    }
  }
}
struct Panel: View {
  static let header: CGFloat = 56
  static let spotlight: CGFloat = 118
  static let support: CGFloat = 76
  static let footer: CGFloat = 38
  static let divider: CGFloat = 1
  /// Dashboard height around the quota list. The cards appear only when there are providers.
  static func chrome(cards shown: Bool) -> CGFloat {
    header + (shown ? spotlight + support : 0) + divider + footer
  }
  @ObservedObject var store: Store
  @ObservedObject var updater: Updater
  @AppStorage("clockTime") var clockTime = false
  @State var copied = false
  @State var sharing = false
  @State var cardImage: NSImage?
  var settings: Bool { store.settings }
  @Environment(\.colorScheme) var scheme
  var dark: Bool { scheme == .dark }
  var ink: Color { dark ? .white : Color(red: 0.09, green: 0.12, blue: 0.17) }
  var muted: Color { ink.opacity(dark ? 0.69 : 0.70) }
  var mint: Color {
    dark ? Color(red: 0.32, green: 0.87, blue: 0.75) : Color(red: 0, green: 0.46, blue: 0.39)
  }
  var warning: Color {
    dark ? Color(red: 1, green: 0.51, blue: 0.44) : Color(red: 0.77, green: 0.20, blue: 0.13)
  }
  var spotlight: some View {
    let all = store.incoming
    let now = Date().timeIntervalSince1970
    let next = all.filter { ($0.1.reset ?? 0) > now }.min { ($0.1.reset ?? 0) < ($1.1.reset ?? 0) }
    return HStack(spacing: 9) {
      summary(all.min { $0.1.left < $1.1.left }, upcoming: false)
      summary(next, upcoming: true)
    }.padding(.horizontal, 14)
  }
  func summary(_ entry: (String, Meter)?, upcoming: Bool) -> some View {
    VStack(alignment: .leading, spacing: 4) {
      Text(upcoming ? "NEXT RESET" : "LOWEST REMAINING").tracking(1).font(
        .system(size: 10, weight: .bold)
      ).foregroundStyle(.white.opacity(0.9))
      if let (name, row) = entry {
        Text(upcoming ? row.countdown : row.percent).font(
          .system(size: 33, weight: .bold, design: .rounded)
        )
        .foregroundStyle(
          !upcoming && row.left <= Double(store.threshold)
            ? Color(red: 1, green: 0.72, blue: 0.58) : .white)
        Text(name + " · " + row.window.rawValue).font(.system(size: 14, weight: .semibold))
        let group = row.group.isEmpty ? "" : row.shortGroup + " · "
        Text(
          group
            + (upcoming
              ? row.percent + " left"
              : (row.reset == nil ? "No reset time" : "In " + row.countdown))
        ).font(.system(size: 14, weight: .medium))
      } else {
        Text(store.busy.isEmpty ? (upcoming ? "No scheduled reset" : "No quota data") : "Checking…")
      }
    }.lineLimit(1).minimumScaleFactor(0.75).padding(.horizontal, 13).frame(
      maxWidth: .infinity, minHeight: Self.spotlight, maxHeight: Self.spotlight, alignment: .leading
    ).foregroundStyle(.white)
      .background {
        Canvas { context, size in
          let w = size.width
          let h = size.height
          let foam =
            upcoming
            ? Color(red: 0.31, green: 1, blue: 0.87) : Color(red: 0.78, green: 0.71, blue: 1)
          let sun = CGRect(x: w - 38, y: 30, width: 17, height: 17)
          context.fill(
            Path(ellipseIn: sun),
            with: .linearGradient(
              Gradient(colors: [.white, upcoming ? .yellow : foam]), startPoint: sun.origin,
              endPoint: CGPoint(x: w - 30, y: 49)))
          for i in 0..<4 {
            let t = CGFloat(i)
            var path = Path()
            path.move(to: CGPoint(x: 0, y: h + 8 - t * 2))
            path.addCurve(
              to: CGPoint(x: w + 1, y: 47 + t * 18),
              control1: CGPoint(x: w * 0.68, y: h + 24 - t * 12),
              control2: CGPoint(x: w * 0.8, y: 48 + t * 25))
            path.addLine(to: CGPoint(x: w + 1, y: h + 1))
            path.closeSubpath()
            context.fill(
              path,
              with: .linearGradient(
                Gradient(colors: [foam.opacity(0), foam.opacity(0.65)]),
                startPoint: CGPoint(x: w * 0.46, y: h), endPoint: CGPoint(x: w, y: 42)))
            context.stroke(path, with: .color(foam.opacity(0.4)), lineWidth: 0.7)
          }
        }.mask(
          LinearGradient(
            colors: [.clear, .clear, .white, .white], startPoint: .leading, endPoint: .trailing)
        )
        .background(
          LinearGradient(
            colors: upcoming
              ? [
                Color(red: 0.02, green: 0.16, blue: 0.21),
                Color(red: 0.02, green: 0.32, blue: 0.35),
                Color(red: 0.04, green: 0.55, blue: 0.51),
              ]
              : [
                Color(red: 0.08, green: 0.09, blue: 0.22),
                Color(red: 0.23, green: 0.19, blue: 0.54),
                Color(red: 0.46, green: 0.39, blue: 0.91),
              ], startPoint: .leading, endPoint: .trailing))
      }.clipShape(RoundedRectangle(cornerRadius: 16))
  }
  var support: some View {
    Link(destination: URL(string: "https://ko-fi.com/papaiatis")!) {
      HStack(spacing: 10) {
        VStack(alignment: .leading, spacing: 3) {
          Text("Enjoying QuotaSurf?").font(.system(size: 14, weight: .bold))
          Text("Your support keeps it free").font(.system(size: 12, weight: .medium))
        }.foregroundStyle(.white)
        Spacer(minLength: 0)
        Label("Buy me a coffee", systemImage: "cup.and.saucer.fill")
          .font(.system(size: 12, weight: .bold))
          .foregroundStyle(Color(red: 0.36, green: 0.13, blue: 0.16))
          .padding(.horizontal, 12).frame(height: 30)
          .background(Color(red: 1, green: 0.87, blue: 0.55), in: Capsule())
      }.lineLimit(1).padding(.horizontal, 14).frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(
          LinearGradient(
            colors: [
              Color(red: 0.25, green: 0.11, blue: 0.26),
              Color(red: 0.52, green: 0.20, blue: 0.30),
              Color(red: 0.86, green: 0.42, blue: 0.30),
            ], startPoint: .leading, endPoint: .trailing),
          in: RoundedRectangle(cornerRadius: 16)
        ).contentShape(Rectangle())
    }.buttonStyle(.plain).help("Support QuotaSurf on Ko-fi").padding(.horizontal, 14)
      .padding(.top, 6).padding(.bottom, 14).frame(height: Self.support)
  }
  func dial(_ row: Meter?) -> some View {
    let valid = row?.expired == false ? row : nil
    let row = valid
    let fraction = (row?.left ?? 0) / 100
    let low = row != nil && fraction <= Double(store.threshold) / 100
    let blue = dark ? Color(red: 0.62, green: 0.62, blue: 1) : Color.indigo
    let color = low ? warning : (row?.window == .weekly ? blue : mint)
    return VStack(spacing: 0) {
      if store.compact {
        Text(row?.percent ?? "—").font(.system(size: 16, weight: .bold, design: .rounded))
          .foregroundStyle(low ? warning : ink)
        Capsule().fill(ink.opacity(0.10)).frame(width: 76, height: 5).overlay(alignment: .leading) {
          Capsule().fill(color.gradient).frame(width: 76 * fraction)
        }.padding(.vertical, 5)
      } else {
        ZStack {
          Circle().trim(from: 0, to: 0.76).stroke(
            ink.opacity(0.10), style: StrokeStyle(lineWidth: 5, lineCap: .round)
          ).rotationEffect(.degrees(133.2))
          Circle().trim(from: 0, to: 0.76 * fraction).stroke(
            color.gradient, style: StrokeStyle(lineWidth: 5, lineCap: .round)
          ).rotationEffect(.degrees(133.2))
          Text(row?.percent ?? "—").font(.system(size: 15, weight: .bold, design: .rounded))
            .foregroundStyle(low ? warning : ink)
        }.frame(width: 58, height: 58)
      }
      Text(
        row?.reset == nil
          ? (row?.left == 100 ? "Idle" : "—") : (clockTime ? row?.timeOfDay : row?.countdown) ?? "—"
      ).font(.system(size: 15, weight: .semibold, design: .rounded))
        .foregroundStyle(ink.opacity(0.9)).lineLimit(1).minimumScaleFactor(0.8).padding(
          .top, store.compact ? 0 : -2)
    }.monospacedDigit().frame(maxWidth: .infinity)
      .accessibilityElement(children: .ignore)
      .accessibilityLabel(
        row.map { $0.window.rawValue + ", " + $0.percent + " left, resets " + $0.resetLabel }
          ?? "Quota unavailable"
      )
      .help(
        row.flatMap { $0.reset == nil ? nil : "Resets " + $0.resetLabel } ?? "No reset scheduled")
  }
  func row(_ provider: Provider) -> some View {
    let name = provider.id
    let rows = store.results[name]?.rows ?? []
    let groups = rows.map(\.group).reduce(into: [String]()) {
      if !$0.contains($1) { $0.append($1) }
    }
    return VStack(spacing: 8) {
      if !groups.isEmpty, let error = store.results[name]?.error {
        HStack {
          Text(
            "Saved " + (store.stamps[name]?.formatted(date: .omitted, time: .shortened) ?? "")
              + " · " + error
          ).font(.caption).foregroundStyle(warning)
          Spacer()
          if !store.busy.contains(name) { Button("Retry") { store.fetch(provider) } }
        }
      }
      if groups.isEmpty {
        HStack {
          ProviderIcon(provider: provider)
          VStack(alignment: .leading) {
            Text(name).bold()
            Text(store.results[name]?.error ?? "Checking…").font(.caption)
          }
          Spacer()
          if !store.busy.contains(name) { Button("Retry") { store.fetch(provider) } }
        }.frame(height: 60)
      }
      ForEach(groups, id: \.self) { group in
        HStack(spacing: 4) {
          HStack(spacing: 9) {
            ProviderIcon(provider: provider)
            VStack(alignment: .leading, spacing: 4) {
              Text(provider.plan ?? name).font(
                .system(size: 14, weight: .semibold))
              if !group.isEmpty {
                Text(rows.first { $0.group == group }?.shortGroup ?? group).font(.system(size: 12))
                  .foregroundStyle(muted)
              }
              if rows.contains(where: { $0.group == group && $0.window == .daily }) {
                Text("Daily · weekly").font(.system(size: 12)).foregroundStyle(muted)
              }
              if let month = rows.first(where: { $0.window == .monthly && !$0.expired }) {
                Text(month.percent + " monthly").font(.system(size: 12, weight: .medium))
                  .foregroundStyle(month.left <= Double(store.threshold) ? warning : muted).help(
                    "Monthly reset: " + month.resetLabel)
              }
            }
          }.frame(width: 158, alignment: .leading)
          ForEach([Window.Place.shortDial, .weeklyDial], id: \.self) { place in
            dial(rows.first { $0.group == group && $0.window.place == place })
              .opacity(store.results[name]?.error == nil ? 1 : 0.6)
          }
        }
      }
    }.padding(.vertical, store.compact ? 7 : 9).contextMenu {
      Button("Refresh " + name) { store.fetch(provider) }.disabled(store.busy.contains(name))
      Button(store.pinned == name ? "Track lowest remaining" : "Track " + name + " in menu bar") {
        store.pinned = store.pinned == name ? automatic : name
      }
      Button("Hide " + name) { store.toggle(provider, false) }
    }
  }
  var sharePreview: some View {
    VStack(spacing: 16) {
      Spacer()
      if let cardImage {
        Image(nsImage: cardImage).resizable().scaledToFit().clipShape(
          RoundedRectangle(cornerRadius: 14))
        Text("Your card includes provider names, quota percentages and today’s date.").font(
          .callout
        ).foregroundStyle(muted).multilineTextAlignment(.center)
        Button(copied ? "Copied" : "Copy image") {
          NSPasteboard.general.clearContents()
          copied = NSPasteboard.general.writeObjects([cardImage])
        }.buttonStyle(.borderedProminent).tint(mint)
      } else {
        Text("Couldn’t render the usage card.")
      }
      Spacer()
    }.padding(20)
  }
  /// Title of the first dial column, which holds five-hour or daily quotas.
  var shortTitle: String {
    let windows = Set(
      store.enabled.flatMap { store.results[$0.id]?.rows ?? [] }.map(\.window))
    guard windows.contains(.daily) else { return "5 hours" }
    return windows.contains(.fiveHour) ? "5h / daily" : "Daily"
  }
  /// Column titles and provider rows, or the welcome message.
  var list: some View {
    VStack(spacing: 0) {
      if store.enabled.isEmpty {
        welcome
      } else {
        HStack(spacing: 4) {
          Text("Quota left").frame(width: 158, alignment: .leading)
          Text(shortTitle).frame(maxWidth: .infinity)
          Text("Weekly").frame(maxWidth: .infinity)
        }.font(.system(size: 12, weight: .semibold)).foregroundStyle(muted).frame(height: 34)
        ForEach(store.enabled) { provider in
          if provider != store.enabled.first { Divider() }
          row(provider)
        }
      }
    }.padding(.horizontal, 20)
  }
  var welcome: some View {
    VStack(spacing: 12) {
      HStack(spacing: -3) {
        ForEach(Provider.all) { ProviderIcon(provider: $0) }
      }
      Text("See your AI limits at a glance").font(.title2.bold())
      Text(
        "Connect a signed-in command-line tool to see how much quota is left and when it resets."
      ).multilineTextAlignment(.center).foregroundStyle(muted)
      Button("Choose providers") {
        store.section = "Providers"
        store.settings = true
      }.buttonStyle(.borderedProminent).tint(mint).controlSize(.large)
    }.padding(.vertical, 54)
  }
  /// Reports the list's natural height so the window can fit it. If the screen is too short,
  /// the list shrinks instead of scrolling.
  var fittedList: some View {
    GeometryReader { area in
      let scale = min(1, max(0.1, area.size.height / max(1, store.listHeight)))
      list.fixedSize(horizontal: false, vertical: true)
        .onGeometryChange(for: CGFloat.self) {
          $0.size.height
        } action: {
          store.listHeight = $0
        }
        .frame(width: area.size.width / scale)
        .scaleEffect(scale, anchor: .topLeading)
    }
  }
  var body: some View {
    VStack(spacing: 0) {
      HStack(spacing: 14) {
        HStack(spacing: 7) {
          Image(nsImage: NSImage(named: "Brand") ?? NSApp.applicationIconImage).resizable()
            .interpolation(.high).frame(width: 38, height: 38)
          Text("Quota\(Text("Surf").foregroundColor(mint))").font(
            .system(size: 23, weight: .bold, design: .rounded)
          ).tracking(-0.6)
          if settings { Text("Settings").font(.headline).foregroundStyle(muted) }
        }
        Spacer()
        if !settings && !sharing && !store.enabled.isEmpty {
          Button {
            cardImage = SurfCard(rows: store.incoming).image()
            sharing = true
            copied = false
          } label: {
            Image(systemName: "square.and.arrow.up").frame(width: 24, height: 28)
          }
          .disabled(store.incoming.isEmpty).help("Preview share card").accessibilityLabel(
            "Preview share card")
          Button {
            store.refresh()
          } label: {
            Image(systemName: "arrow.clockwise").frame(width: 24, height: 28)
          }.disabled(!store.busy.isEmpty).help("Refresh usage (⌘R)").keyboardShortcut("r")
            .accessibilityLabel("Refresh usage")
        }
        Button {
          if sharing {
            sharing = false
            cardImage = nil
          } else {
            store.settings.toggle()
          }
        } label: {
          if settings || sharing {
            Text("Done").fontWeight(.semibold).foregroundStyle(mint)
          } else {
            Image(systemName: "gearshape")
          }
        }.help(settings || sharing ? "Done" : "Settings")
      }.buttonStyle(.plain).font(.system(size: 16, weight: .medium)).padding(.horizontal, 20).frame(
        height: Self.header)
      if sharing {
        sharePreview
      } else if settings {
        Preferences(store: store, updater: updater).tint(mint)
      } else {
        TimelineView(.everyMinute) { _ in
          VStack(spacing: 0) {
            if !store.enabled.isEmpty { spotlight }
            fittedList
            if !store.enabled.isEmpty { support }
          }
        }
      }
      Divider()
      HStack {
        if let version = updater.available, !settings {
          Button("Update to \(version)") { updater.check() }
            .buttonStyle(.plain).fontWeight(.semibold).foregroundStyle(mint)
        } else if store.enabled.isEmpty || settings {
          Text(
            "QuotaSurf · "
              + (Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
                ?? "development"))
        } else if !store.busy.isEmpty {
          ProgressView().controlSize(.small)
          Text("Refreshing…")
        } else if let date = store.updated {
          Text(
            (store.results.values.contains { $0.error != nil } ? "Partial · " : "Checked ")
              + date.formatted(date: .omitted, time: .shortened))
        }
        Spacer()
        if !settings && !sharing && !store.enabled.isEmpty {
          Button {
            store.compact.toggle()
          } label: {
            Label(
              store.compact ? "Dials" : "Compact",
              systemImage: store.compact ? "circle.grid.2x2" : "list.bullet")
          }.help(store.compact ? "Show dials" : "Compact rows").buttonStyle(.plain)
        }
        Divider().frame(height: 12)
        Button("Quit") { NSApp.terminate(nil) }.buttonStyle(.plain).keyboardShortcut("q")
      }.font(.system(size: 12, weight: .medium)).foregroundStyle(muted).padding(.horizontal, 20)
        .frame(height: Self.footer)
    }.foregroundStyle(ink).frame(maxWidth: .infinity, maxHeight: .infinity)
      .background(
        dark
          ? Color(red: 0.054, green: 0.077, blue: 0.137) : Color(red: 0.986, green: 0.99, blue: 1)
      )
      .clipShape(RoundedRectangle(cornerRadius: 18))
      .overlay(RoundedRectangle(cornerRadius: 18).strokeBorder(ink.opacity(0.14)))
  }
}
final class UsageWindow: NSPanel {
  override var canBecomeKey: Bool { true }
  override func resignKey() {
    super.resignKey()
    orderOut(nil)
  }
  override func cancelOperation(_ sender: Any?) { orderOut(nil) }
}

@main @MainActor
class AppDelegate: NSObject, NSApplicationDelegate, UNUserNotificationCenterDelegate {
  static func main() {
    defaults.register(defaults: ["minutes": 10, "threshold": 15])
    let app = NSApplication.shared
    let delegate = AppDelegate()
    app.delegate = delegate
    withExtendedLifetime(delegate) { app.run() }
  }
  let store = Store()
  let updater = Updater()
  let panel = UsageWindow(
    contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
    backing: .buffered, defer: false)
  let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
  func applicationDidFinishLaunching(_ notification: Notification) {
    UNUserNotificationCenter.current().delegate = self
    let button = item.button!
    let mark = NSImage(size: NSSize(width: 20, height: 18), flipped: false) { _ in
      NSColor.black.set()
      NSBezierPath(ovalIn: NSRect(x: 14, y: 11, width: 4, height: 4)).fill()
      let wave = NSBezierPath()
      wave.move(to: NSPoint(x: 1, y: 2))
      wave.curve(
        to: NSPoint(x: 13, y: 8), controlPoint1: NSPoint(x: 1, y: 13),
        controlPoint2: NSPoint(x: 13, y: 16))
      wave.curve(
        to: NSPoint(x: 19, y: 2), controlPoint1: NSPoint(x: 5, y: 11),
        controlPoint2: NSPoint(x: 6, y: -1))
      wave.curve(
        to: NSPoint(x: 1, y: 2), controlPoint1: NSPoint(x: 13, y: 6),
        controlPoint2: NSPoint(x: 6, y: -2))
      wave.fill()
      let crest = NSBezierPath()
      crest.move(to: NSPoint(x: 3, y: 12))
      crest.curve(
        to: NSPoint(x: 12, y: 15), controlPoint1: NSPoint(x: 6, y: 15),
        controlPoint2: NSPoint(x: 8, y: 16))
      crest.lineWidth = 2
      crest.lineCapStyle = .round
      crest.stroke()
      return true
    }
    mark.isTemplate = true
    mark.accessibilityDescription = "QuotaSurf"
    button.image = mark
    button.target = self
    button.action = #selector(clicked)
    // Keep the default left-click events and add right-click.
    let leftClick = NSEvent.EventTypeMask(rawValue: UInt64(button.sendAction(on: [])))
    button.sendAction(on: leftClick.union(.rightMouseUp))
    panel.isOpaque = false
    panel.backgroundColor = .clear
    panel.hasShadow = true
    panel.level = .popUpMenu
    panel.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
    let host = NSHostingView(rootView: Panel(store: store, updater: updater))
    host.sizingOptions = []
    panel.contentView = host
    store.button = button
    store.applyTheme()
    store.resize = { [weak self] in if self?.panel.isVisible == true { self?.position() } }
    NSWorkspace.shared.notificationCenter.addObserver(
      self, selector: #selector(wake), name: NSWorkspace.didWakeNotification, object: nil)
    NotificationCenter.default.addObserver(
      self, selector: #selector(reposition),
      name: NSApplication.didChangeScreenParametersNotification, object: nil)
    store.show = { [weak self] in self?.show() }
    updater.start()
    store.schedule()
    if store.alerts || store.resetAlerts {
      store.authorize()
    } else {
      store.refreshPermission()
    }
    store.refresh()
    if store.installed.count < Provider.all.count { Task { await store.scan() } }
    store.updateIcon()
    if !defaults.bool(forKey: "shownQuotaSurf") {
      DispatchQueue.main.async { if !self.panel.isVisible { self.show() } }
      defaults.set(true, forKey: "shownQuotaSurf")
    }
  }
  @objc func wake() { store.wake() }
  @objc func reposition() { if panel.isVisible { position() } }
  func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool
  {
    if !panel.isVisible { show() }
    return true
  }
  lazy var menu: NSMenu = {
    let menu = NSMenu()
    menu.addItem(withTitle: "Show QuotaSurf", action: #selector(show), keyEquivalent: "").target =
      self
    menu.addItem(
      withTitle: "Quit", action: #selector(NSApplication.terminate), keyEquivalent: ""
    ).target = NSApp
    return menu
  }()
  @objc func clicked() {
    if NSApp.currentEvent?.type == .rightMouseUp { showMenu() } else { toggle() }
  }
  func showMenu() {
    // A status item with a menu opens it on every click, so attach it only while it is open.
    item.menu = menu
    item.button?.performClick(nil)
    item.menu = nil
  }
  func toggle() {
    if panel.isVisible { panel.orderOut(nil) } else { show() }
  }
  @objc func show() {
    store.refreshPermission()
    store.wake()
    position()
    // Lay out once so the list height is known before the window appears.
    panel.contentView?.layoutSubtreeIfNeeded()
    position()
    panel.makeKeyAndOrderFront(nil)
  }
  func position() {
    guard let button = item.button, let window = button.window else { return }
    let anchor = window.convertToScreen(button.convert(button.bounds, to: nil))
    let screen =
      (panel.isVisible
        ? panel.screen : NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) })
      ?? window.screen ?? NSScreen.main
    guard let screen else { return }
    let visible = screen.visibleFrame.insetBy(dx: 8, dy: 8)
    let top = min(visible.maxY, screen.frame.maxY - NSStatusBar.system.thickness - 6)
    let width = min(410, visible.width)
    let ideal =
      store.settings
      ? 740 : max(465, Panel.chrome(cards: !store.enabled.isEmpty) + store.listHeight)
    let height = min(ideal, top - visible.minY)
    let center = screen.frame.intersects(anchor) ? anchor.midX : NSEvent.mouseLocation.x
    let x = min(max(visible.minX, center - width / 2), visible.maxX - width)
    panel.setFrame(NSRect(x: x, y: top - height, width: width, height: height), display: true)
  }
  nonisolated func userNotificationCenter(
    _ center: UNUserNotificationCenter, willPresent notification: UNNotification,
    withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
  ) {
    var options: UNNotificationPresentationOptions = [.banner, .list]
    if notification.request.content.sound != nil { options.insert(.sound) }
    completionHandler(options)
  }
}
