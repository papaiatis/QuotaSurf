import ServiceManagement
import SwiftUI

struct Preferences: View {
  @ObservedObject var store: Store

  @State private var login = SMAppService.mainApp.status == .enabled
  @State private var loginError = ""
  @AppStorage("silent") private var silent = false
  @AppStorage("clockTime") private var clockTime = false
  var general: some View {
    Group {
      Section("Menu bar") {
        Picker("Track", selection: $store.pinned) {
          ForEach([automatic] + store.enabled, id: \.self) { Text($0) }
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
      Section {
        Text(
          "QuotaSurf uses your signed-in command-line tools. Only quota values and timestamps are cached on this Mac."
        ).font(.callout).foregroundStyle(.secondary)
      }
    }
  }
  var connections: some View {
    Section {
      ForEach(providers, id: \.self) { name in
        let present = store.installed.contains(name)
        let active = store.enabled.contains(name)
        Toggle(isOn: Binding(get: { active }, set: { store.toggle(name, $0) })) {
          HStack {
            ProviderIcon(name: name)
            VStack(alignment: .leading, spacing: 4) {
              Text(name).fontWeight(.semibold)
              Text(
                !present
                  ? "Missing CLI · " + (binaries[name] ?? name)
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
              Text(
                [
                  "Claude": "claude auth login", "Codex": "codex login", "Antigravity": "agy login",
                  "OpenCode": "opencode auth login",
                ][name] ?? name
              ).monospaced().textSelection(.enabled)
            } else {
              let sites = [
                "Claude": "https://code.claude.com/docs/en/quickstart",
                "Codex": "https://developers.openai.com/codex/cli/",
                "Antigravity": "https://antigravity.google/docs/getting-started/",
                "OpenCode": "https://opencode.ai/docs/",
              ]
              if let site = sites[name], let url = URL(string: site) {
                Link("Installation guide ↗", destination: url)
              }
            }
            Spacer()
            if present { Button("Retry") { store.fetch(name) } }
          }.font(.callout)
        }
      }
      Button("Scan for installed tools") {
        store.installed = providers.filter { executable($0) != nil }
        store.refresh()
      }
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
        ForEach(store.enabled, id: \.self) { name in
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
