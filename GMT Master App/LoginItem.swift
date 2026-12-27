import Observation
import OSLog
import ServiceManagement

/// Whether the app opens at login. The system keeps it, and it can also be changed in System Settings.
@MainActor
@Observable
final class LoginItem {
    var isOn = LoginItem.isRegistered {
        didSet { if isOn != Self.isRegistered { apply() } }
    }
    /// Whether it was turned off in System Settings, which is then the only place to allow it again.
    private(set) var needsApproval = SMAppService.mainApp.status == .requiresApproval

    private static var isRegistered: Bool { [.enabled, .requiresApproval].contains(SMAppService.mainApp.status) }

    /// Call when it may have been changed in System Settings.
    func refresh() {
        needsApproval = SMAppService.mainApp.status == .requiresApproval
        isOn = Self.isRegistered
    }

    private func apply() {
        do {
            if isOn { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
        } catch {
            Logger.saver.error("Couldn't change Open at login: \(error.localizedDescription, privacy: .public)")
        }
        refresh()
    }
}
