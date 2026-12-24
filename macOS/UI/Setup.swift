import ServiceManagement
import SwiftUI

struct LoginRow: View {
    @EnvironmentObject private var model: AppModel
    var body: some View {
        PreferenceRow(
            tr("Beim Anmelden starten"),
            model.autostart == .requiresApproval
                ? tr("macOS wartet auf deine Freigabe.") : "",
            icon: "power"
        ) {
            HStack {
                if model.autostart == .requiresApproval {
                    Button(tr("Anmeldeobjekte")) { SMAppService.openSystemSettingsLoginItems() }
                }
                Toggle(
                    tr("Beim Anmelden starten"),
                    isOn: Binding(
                        get: {
                            model.autostart == .enabled || model.autostart == .requiresApproval
                        }, set: model.setAutostart)
                ).labelsHidden().toggleStyle(SpokelloSwitch()).controlSize(.small)
            }
        }
    }
}

/// The app owns permissions, downloads and dictation. This object coordinates the visible step.
@MainActor
final class SetupSession: NSObject, ObservableObject {
    let model: AppModel
    @Published var pull: CGFloat = 0
    private(set) var previousStep: SetupStep = .language
    #if SPOKELLO_DEV
        @Published var original = false
        override init() { model = AppModel() }
    #else
        let original = false
    #endif

    init(model: AppModel) { self.model = model }

    var step: SetupStep {
        if model.prefs.step == 0 && model.prefs.choosingRoute == true { return .recognition }
        return SetupStep(rawValue: model.prefs.step) ?? .language
    }

    var speechReady: Bool {
        model.speechReady && model.expiredProvider != model.prefs.provider
    }

    var navigationBlocked: Bool {
        model.busy || model.keyBusy || model.isLocked || model.closing || model.editingKey != nil
            || model.practiceActive || model.local.operation != nil
    }

    func go(_ destination: SetupStep) {
        previousStep = step
        if pull != 0 { pull = 0 }
        model.goToStep(destination.setupID, choosingRoute: destination == .recognition)
    }
}
