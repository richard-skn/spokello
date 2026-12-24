import AVFoundation
import SwiftUI

struct PermissionControls: View {
    @EnvironmentObject private var model: AppModel
    var title = ""

    var body: some View {
        PanelGroup(title) {
            PreferenceRow(tr("Mikrofon"), icon: "mic") {
                if model.micPermission == .restricted {
                    InfoBadge(name: tr("Eingeschränkt"))
                } else {
                    status(model.hasMic)
                }
            }
            if model.needsInsertion {
                FineLine()
                PreferenceRow(tr("Text einfügen"), destination, icon: "text.cursor") {
                    status(model.insertionReady)
                }
                if !model.insertionReady {
                    InsertionSteps(guide: .current, selectingApps: model.granted)
                        .padding(.horizontal, 16).padding(.bottom, 16)
                }
            } else if model.needsInputAccess {
                FineLine()
                PreferenceRow(tr("Eingabeüberwachung"), icon: "keyboard") {
                    status(model.inputAccess)
                }
            }
            if !model.setup {
                FineLine()
                PermissionAction().frame(maxWidth: .infinity, alignment: .trailing)
                    .padding(.horizontal, 16).padding(.vertical, 12)
            }
        }
        .task {
            guard !model.isolated else { return }
            while !Task.isCancelled {
                if model.permissionTask == nil { model.refreshPermissions() }
                do { try await Task.sleep(for: .seconds(2)) } catch { return }
            }
        }
    }

    private var destination: String {
        guard !model.insertionReady else { return "" }
        if let id = model.blockedInsertionApp,
            let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id)
        {
            return String(url.deletingPathExtension().lastPathComponent.prefix(64))
        }
        return model.permissionTask == nil
            ? tr("„Diktat einrichten“ öffnet die Systemeinstellungen.")
            : AppLanguage.localized(InsertionGuide.current.rawValue)
    }

    private func status(_ allowed: Bool) -> some View {
        InfoBadge(name: allowed ? tr("Erlaubt") : tr("Zugriff fehlt"), good: allowed)
    }
}

struct PermissionAction: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        Button {
            if model.permissionTask != nil {
                model.stopPermissionSetup()
            } else if model.permissionsReady {
                model.openPrivacy(model.needsInsertion ? "Accessibility" : "Microphone")
            } else {
                model.setUpDictation()
            }
        } label: {
            Text(label).frame(minWidth: 110, minHeight: model.setup ? 41 : 36)
        }
        .buttonStyle(PrimaryButton())
        .disabled(model.busy || model.keyBusy || model.isLocked)
        .accessibilityIdentifier("dictation.permissions")
    }

    private var label: String {
        if model.permissionTask != nil { return tr("Abbrechen") }
        return model.permissionsReady ? tr("Verwalten") : tr("Diktat einrichten")
    }
}
