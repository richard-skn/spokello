import AVFoundation
import SwiftUI

struct PermissionControls: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        PanelGroup {
            permission("Mikrofon", "mic", granted: model.hasMic) {
                if model.hasMic { model.openPrivacy("Microphone") } else { model.microphoneAccess(test: false) }
            }.disabled(model.micPermission == .restricted)
            FineLine()
            permission("Text einfügen", "text.cursor", granted: model.granted) {
                if model.granted { model.openPrivacy("Accessibility") } else { model.askAccessibility() }
            }.help(InsertionGuide.current.rawValue)
            FineLine()
            permission("Eingabeüberwachung", "keyboard", granted: model.inputAccess, optional: true) {
                if model.inputAccess { model.openPrivacy("ListenEvent") } else { model.askInputAccess() }
            }.help("Optional für einzelne Sondertasten, falls die Freigabe zum Einfügen fehlt.")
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
                    InfoBadge(name: "Erlaubt", good: true)
                } else if optional {
                    Text("Optional").font(.callout).foregroundStyle(Color.supportingText)
                } else if symbol == "mic" && model.micPermission == .restricted {
                    Text("Eingeschränkt").font(.callout)
                }
                Button(action: action) {
                    Text(granted ? "Verwalten" : "Erlauben").frame(width: 82)
                }
                .buttonStyle(TextAction())
                .accessibilityLabel(title + (granted ? " verwalten" : " erlauben"))
            }
        }
    }
}

struct PermissionsPage: View {
    var body: some View {
        PageColumn { PermissionControls() }
    }
}
