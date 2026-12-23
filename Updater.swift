import Sparkle
import SwiftUI

/// Checks GitHub for new releases and installs them with Sparkle. A scheduled check only fills
/// `available`, which the dashboard shows as a button. Sparkle's own window opens on a click.
@MainActor final class Updater: NSObject, ObservableObject {
  /// Version that the user can install.
  @Published private(set) var available: String?
  @Published private(set) var canCheck = false
  private lazy var controller = SPUStandardUpdaterController(
    startingUpdater: false, updaterDelegate: self, userDriverDelegate: self)

  var automatic: Bool {
    get { controller.updater.automaticallyChecksForUpdates }
    set {
      objectWillChange.send()
      controller.updater.automaticallyChecksForUpdates = newValue
    }
  }

  func start() {
    let updater = controller.updater
    do { try updater.start() } catch {
      NSLog("Updates are not available: %@", error.localizedDescription)
      return
    }
    updater.publisher(for: \.canCheckForUpdates).assign(to: &$canCheck)
    // The scheduled check runs once a day. Without this one, the button would be gone after a
    // restart until the next day.
    if updater.automaticallyChecksForUpdates { updater.checkForUpdateInformation() }
  }

  /// Opens the window for the update that was found, or checks for one.
  func check() { controller.updater.checkForUpdates() }
}

extension Updater: SPUUpdaterDelegate {
  func updater(_ updater: SPUUpdater, didFindValidUpdate item: SUAppcastItem) {
    available = item.displayVersionString
  }
  func updaterDidNotFindUpdate(_ updater: SPUUpdater, error: any Error) { available = nil }
  func updater(
    _ updater: SPUUpdater, userDidMake choice: SPUUserUpdateChoice,
    forUpdate updateItem: SUAppcastItem, state: SPUUserUpdateState
  ) {
    if choice == .skip { available = nil }
  }
}

extension Updater: @preconcurrency SPUStandardUserDriverDelegate {
  var supportsGentleScheduledUpdateReminders: Bool { true }
  func standardUserDriverShouldHandleShowingScheduledUpdate(
    _ update: SUAppcastItem, andInImmediateFocus immediateFocus: Bool
  ) -> Bool { false }
}
