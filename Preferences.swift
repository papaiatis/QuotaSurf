import ServiceManagement
import SwiftUI

struct Preferences: View {
  @ObservedObject var store: Store
  @ObservedObject var updater: Updater

  @State private var login = SMAppService.mainApp.status == .enabled
  @State private var loginError = ""
  @State private var locationErrors = [String: String]()
  @AppStorage("silent") private var silent = false
  @AppStorage("clockTime") private var clockTime = false
  var general: some View {
    Group {
      Section("Menu bar") {
        Picker("Track", selection: $store.pinned) {
          ForEach([automatic] + store.enabled.map(\.id), id: \.self) { Text($0) }
        }
        Picker("Show", selection: $store.display) {
          ForEach(["Percent", "Provider + %", "Icon only"], id: \.self) { Text($0) }
        }
        Picker("Refresh", selection: $store.interval) {
          ForEach([0, 5, 10, 15, 30, 60], id: \.self) {
            Text($0 == 0 ? "Manually" : "Every \($0) min").tag($0)
          }
        }
        Toggle(
          "Open at login",
          isOn: Binding(
            get: { login },
            set: { on in
              do {
                if on {
                  try SMAppService.mainApp.register()
                } else {
                  try SMAppService.mainApp.unregister()
                }
                loginError =
                  SMAppService.mainApp.status == .requiresApproval
                  ? "Allow QuotaSurf in Login Items." : ""
              } catch { loginError = "Move QuotaSurf to Applications and check Login Items." }
              login = SMAppService.mainApp.status == .enabled
            }))
        if !loginError.isEmpty {
          Button(loginError) { SMAppService.openSystemSettingsLoginItems() }
        }
      }
      Section("Dashboard") {
        Picker("Appearance", selection: $store.theme) {
          ForEach(["System", "Light", "Dark"], id: \.self) { Text($0) }
        }.pickerStyle(.segmented)
        Toggle("Compact rows", isOn: $store.compact)
        Toggle("Show reset dates instead of countdowns", isOn: $clockTime)
      }
      Section("Updates") {
        Toggle(
          "Check for updates automatically",
          isOn: Binding(get: { updater.automatic }, set: { updater.automatic = $0 }))
        Button(updater.available.map { "Update to \($0)…" } ?? "Check now") { updater.check() }
          .disabled(!updater.canCheck)
      }
      Section {
        Text(
          "QuotaSurf uses your signed-in command-line tools. Only quota values and timestamps are cached on this Mac."
        ).font(.callout).foregroundStyle(.secondary)
      }
    }
  }
  func chooseLocation(of provider: Provider) {
    let panel = NSOpenPanel()
    panel.message = "Choose the folder that contains “\(provider.binary)”"
    panel.prompt = "Choose"
    // A folder, not the file: the dialog can replace a link such as /opt/homebrew/bin/codex with
    // its target, which changes with each CLI update.
    panel.canChooseFiles = false
    panel.canChooseDirectories = true
    panel.showsHiddenFiles = true
    NSApp.activate()
    let response = panel.runModal()
    // The dashboard closes when the file dialog takes the keyboard.
    store.show?()
    guard response == .OK, let folder = panel.url else { return }
    let path = folder.appendingPathComponent(provider.binary).path
    guard CLISearch.isProgram(path) else {
      locationErrors[provider.id] = "No “\(provider.binary)” command in \(folder.path)"
      return
    }
    locationErrors[provider.id] = nil
    store.choose(provider, path: path)
  }
  var connections: some View {
    Section {
      ForEach(Provider.all) { provider in
        let name = provider.id
        let present = store.installed.contains(provider)
        let active = store.enabled.contains(provider)
        Toggle(isOn: Binding(get: { active }, set: { store.toggle(provider, $0) })) {
          HStack {
            ProviderIcon(provider: provider)
            VStack(alignment: .leading, spacing: 4) {
              Text(name).fontWeight(.semibold)
              Text(
                !present
                  ? "Missing CLI · " + provider.binary
                  : !active
                    ? "Off"
                    : store.busy.contains(name)
                      ? "Checking…" : store.results[name]?.error ?? "Connected"
              )
              .font(.caption).foregroundStyle(.secondary)
            }
          }
        }.disabled(!present && !active)
        if !present || (active && store.results[name]?.error != nil) {
          HStack {
            if present {
              Text("Sign in from Terminal").foregroundStyle(.secondary)
              Text(provider.signIn).monospaced().textSelection(.enabled)
            } else {
              if let url = URL(string: provider.guide) {
                Link("Installation guide ↗", destination: url)
              }
            }
            Spacer()
            if present {
              Button("Retry") { store.fetch(provider) }
            } else {
              Button("Choose location…") { chooseLocation(of: provider) }
            }
          }.font(.callout)
        }
        if !present, let error = locationErrors[provider.id] {
          Text(error).font(.callout).foregroundStyle(.red)
        }
        if let path = provider.chosenPath {
          HStack {
            Text(path).lineLimit(1).truncationMode(.middle).foregroundStyle(.secondary).help(path)
            Spacer()
            Button("Find automatically") { store.choose(provider, path: nil) }
          }.font(.callout)
        }
      }
      Button(store.scanning ? "Scanning…" : "Scan for installed tools") {
        Task {
          await store.scan()
          store.refresh()
        }
      }.disabled(store.scanning)
    } header: {
      Text("Provider connections")
    } footer: {
      Text(
        "Install the CLI and sign in from Terminal, then scan again. The desktop app alone may not include a CLI."
      )
    }
  }
  var notifications: some View {
    Group {
      Section("Notifications") {
        Toggle("Low quota", isOn: $store.alerts)
        Picker("Highlight and warn at", selection: $store.threshold) {
          ForEach([5, 10, 15, 20, 25, 30, 50], id: \.self) { Text("\($0)% left").tag($0) }
        }
        Toggle("Quota restored after reset", isOn: $store.resetAlerts)
        Toggle("Silent notifications", isOn: $silent)
        HStack {
          Button("Send test notification") { store.sendTestNotification() }
          if !store.testStatus.isEmpty {
            Spacer()
            Text(store.testStatus).font(.caption).foregroundStyle(.secondary)
          }
        }
        if store.denied {
          Button(
            store.bannersDisabled
              ? "Enable notification banners in System Settings"
              : "Allow notifications in System Settings"
          ) {
            NSWorkspace.shared.open(
              URL(string: "x-apple.systempreferences:com.apple.Notifications-Settings.extension")!)
          }
        }
        if store.interval == 0 {
          Text("Manual refresh is on. Alerts are checked when you refresh.").foregroundStyle(
            .secondary)
        }
      }
      .onAppear { store.refreshPermission() }
      Section("Allow alerts from") {
        ForEach(store.enabled.map(\.id), id: \.self) { name in
          Toggle(
            name,
            isOn: Binding(
              get: { !store.mutedProviders.contains(name) },
              set: { allowed in
                if allowed {
                  store.mutedProviders.remove(name)
                } else {
                  store.mutedProviders.insert(name)
                }
              }))
        }
      }
    }
  }
  var body: some View {
    VStack(spacing: 4) {
      Picker("Settings", selection: $store.section) {
        ForEach(["General", "Providers", "Alerts"], id: \.self) { Text($0) }
      }.pickerStyle(.segmented).labelsHidden().padding(.horizontal, 18)
      Form {
        switch store.section {
        case "Providers": connections
        case "Alerts": notifications
        default: general
        }
      }.formStyle(.grouped).toggleStyle(.switch).scrollContentBackground(.hidden)
    }
  }
}
