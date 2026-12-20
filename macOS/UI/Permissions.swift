import AVFoundation
import SwiftUI

struct PermissionControls: View {
    @EnvironmentObject private var model: AppModel
    var title = ""

    var body: some View {
        PanelGroup(title) {
            permission(tr("Mikrofon"), "mic", granted: model.hasMic) {
                if model.hasMic { model.openPrivacy("Microphone") } else { model.microphoneAccess(test: false) }
            }.disabled(model.micPermission == .restricted)
            FineLine()
            permission(tr("Text einfügen"), "text.cursor", granted: model.granted) {
                if model.granted { model.openPrivacy("Accessibility") } else { model.askAccessibility() }
            }.help(AppLanguage.localized(InsertionGuide.current.rawValue))
            FineLine()
            permission(tr("Eingabeüberwachung"), "keyboard", granted: model.inputAccess, optional: true) {
                if model.inputAccess { model.openPrivacy("ListenEvent") } else { model.askInputAccess() }
            }.help(tr("Optional für einzelne Sondertasten, falls die Freigabe zum Einfügen fehlt."))
        }
        .disabled(model.busy || model.keyBusy || model.isLocked)
        .task {
            guard !model.isolated else { return }
            while !Task.isCancelled {
                model.refreshPermissions()
                do { try await Task.sleep(for: .seconds(2)) } catch { return }
            }
        }
        .onDisappear { model.accessHelper.close() }
    }

    private func permission(
        _ title: String, _ symbol: String, granted: Bool, optional: Bool = false, action: @escaping () -> Void
    ) -> some View {
        PreferenceRow(title, icon: symbol) {
            HStack(spacing: 14) {
                if granted {
                    InfoBadge(name: tr("Erlaubt"), good: true)
                } else if optional {
                    Text(tr("Optional")).font(.callout).foregroundStyle(Color.supportingText)
                } else if symbol == "mic" && model.micPermission == .restricted {
                    Text(tr("Eingeschränkt")).font(.callout)
                }
                Button(action: action) {
                    Text(granted ? tr("Verwalten") : tr("Erlauben")).frame(width: 82)
                }
                .buttonStyle(TextAction())
                .accessibilityLabel(granted ? tr("{0} verwalten", title) : tr("{0} erlauben", title))
            }
        }
    }
}
