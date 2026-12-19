import SwiftUI

struct RootView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.accessibilityReduceMotion) private var reduced

    var body: some View {
        ZStack(alignment: .bottom) {
            if !model.startupError.isEmpty {
                VStack(spacing: 16) {
                    Wordmark()
                    EmptyMessage(
                        icon: "exclamationmark.triangle", title: "Der lokale Speicher ist nicht erreichbar",
                        hint: model.startupError)
                    Button("Whisperless beenden") { NSApp.terminate(nil) }.controlSize(.large)
                }.frame(maxWidth: .infinity, maxHeight: .infinity).background(Color.page)
            } else if model.setup {
                SetupView()
            } else {
                HStack(spacing: 0) {
                    Sidebar()
                    Rectangle().fill(Color.edge).frame(width: 1).background(Color.page).accessibilityHidden(true)
                    VStack(spacing: 0) {
                        if !model.pending.isEmpty && !model.busy && model.selected != .history {
                            HStack(spacing: 10) {
                                Image(systemName: "text.bubble").foregroundStyle(Color.whisper).accessibilityHidden(
                                    true)
                                Text(
                                    model.pending.count == 1
                                        ? "Diktat bereit" : "\(model.pending.count) Diktate bereit"
                                ).fontWeight(.medium)
                                Spacer()
                                Button("Ziel wählen") { model.presentDraft() }
                            }
                            .padding(.horizontal, 16).padding(.vertical, 9)
                            .background(Color.whisper.opacity(0.07), in: RoundedRectangle(cornerRadius: 12))
                            .padding(.horizontal, 30).padding(.bottom, 15)
                        }
                        page.accessibilityElement(children: .contain).accessibilityLabel(model.selected.rawValue)
                            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    }.padding(.top, 36).background(WorkspaceMaterial(role: .content))
                }
            }
            if let notice = model.notice {
                HStack(spacing: 11) {
                    Image(systemName: notice.error ? "exclamationmark.circle.fill" : "checkmark.circle.fill")
                        .font(.system(size: 16)).foregroundStyle(notice.error ? Color.orange : Color.green)
                        .accessibilityHidden(true)
                    Text(notice.text).font(.system(size: 13, weight: .medium)).lineSpacing(2)
                        .fixedSize(horizontal: false, vertical: true).frame(maxWidth: 440, alignment: .leading)
                    Button {
                        model.notice = nil
                    } label: {
                        Image(systemName: "xmark").font(.system(size: 11, weight: .semibold))
                    }
                    .buttonStyle(.plain).accessibilityLabel("Schließen")
                }
                .padding(.horizontal, 15).padding(.vertical, 12)
                .background(.thickMaterial, in: RoundedRectangle(cornerRadius: 15, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 15, style: .continuous).stroke(Color.edge))
                .shadow(color: .black.opacity(0.12), radius: 15, y: 4)
                .padding(.bottom, model.setup ? 78 : 22)
                .transition(.opacity)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .protectedWhileLocked(model.isLocked)
        .tint(Color.whisper).ignoresSafeArea()
        .animation(reduced ? nil : .easeOut(duration: 0.14), value: model.notice?.id)
        .sheet(item: $model.reviewDraft) { draft in
            DraftReview(draft: draft)
                .protectedWhileLocked(model.isLocked)
                .interactiveDismissDisabled()
        }
    }

    @ViewBuilder private var page: some View {
        switch model.selected {
        case .home: Overview()
        case .history: HistoryView()
        case .notes: NotesView()
        case .meetings: MeetingPage()
        case .shortcuts: ShortcutSettings()
        case .audio: AudioSettings()
        case .account: AccountPage()
        case .permissions: PermissionsPage()
        case .privacy: PrivacyPage()
        case .general: GeneralPage()
        }
    }
}

private struct Sidebar: View {
    @EnvironmentObject private var model: AppModel
    @UIState private var hover: SectionID?

    var body: some View {
        GeometryReader { bounds in
            navigation(compact: bounds.size.height < 650)
        }.frame(width: 206).background(WorkspaceMaterial(role: .sidebar))
    }

    private func navigation(compact: Bool) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Wordmark(size: 16.5, animated: true).padding(.horizontal, 10)
                .padding(.top, compact ? 36 : 45).padding(.bottom, compact ? 16 : 25)
            ScrollView {
                VStack(alignment: .leading, spacing: compact ? 2 : 3) {
                    ForEach(SectionID.allCases) { item in
                        if item == .shortcuts {
                            Text("Einstellungen").font(.system(size: 11.5, weight: .semibold)).foregroundStyle(
                                Color.supportingText
                            )
                            .padding(.leading, 11).padding(.top, compact ? 12 : 23).padding(.bottom, 4)
                        }
                        row(item, compact: compact)
                    }
                }.padding(.horizontal, 2)
            }
            Button {
                if model.meeting.active {
                    model.navigate(.meetings)
                } else if !model.prefs.complete {
                    model.resumeSetup()
                } else if !model.shortcutsReady {
                    model.navigate(.shortcuts)
                } else if !model.speechReady {
                    model.navigate(.account)
                } else if !model.hasMic {
                    model.navigate(.permissions)
                } else if !model.microphoneAvailable {
                    model.navigate(.audio)
                } else if !model.granted {
                    model.navigate(.permissions)
                } else if model.privateMode {
                    model.navigate(.privacy)
                } else {
                    model.navigate(.audio)
                }
            } label: {
                HStack(spacing: 10) {
                    Circle().fill(model.busy ? Color.whisper : model.ready ? Color.green : Color.orange)
                        .frame(width: 8, height: 8)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(model.status).font(.system(size: 12.5, weight: .medium))
                        Text(
                            model.prefs.isLocal
                                ? "Lokal · " + SpeechCatalog.title(model.prefs.batchModel).capitalized
                                : (model.prefs.liveEnabled ? "Live-Transkription" : "Nach dem Diktat")
                        )
                        .font(.system(size: 11)).foregroundStyle(Color.supportingText)
                    }
                    Spacer()
                }.contentShape(Rectangle()).padding(.horizontal, 12).padding(.vertical, 15)
            }.buttonStyle(.plain).help("Status und zugehörige Einstellungen").padding(.bottom, 5)
        }.padding(.horizontal, 11)
    }

    private func spokenLabel(_ item: SectionID) -> String {
        switch item {
        case .permissions where !model.permissionsReady: return "Berechtigungen, Zugriff fehlt"
        case .privacy where model.privateMode: return "Datenschutz, Privatmodus aktiv"
        default: return item.rawValue
        }
    }

    private func row(_ item: SectionID, compact: Bool) -> some View {
        let selected = item == model.selected
        return Button {
            model.navigate(item)
        } label: {
            HStack(spacing: 10) {
                Image(systemName: item.icon)
                    .symbolVariant(selected ? .fill : .none)
                    .frame(width: 20).font(.system(size: 15, weight: .medium))
                    .foregroundStyle(selected ? Color.whisper : Color.primary.opacity(0.75))
                    .overlay(alignment: .topTrailing) {
                        if item == .permissions && !model.permissionsReady {
                            Image(systemName: "exclamationmark.circle.fill").font(.system(size: 11))
                                .symbolRenderingMode(.palette).foregroundStyle(.white, .orange)
                                .background(Color.navigation, in: Circle()).offset(x: 4, y: -4)
                        }
                    }
                    .accessibilityHidden(true)
                Text(item.rawValue).font(.system(size: 13.5, weight: selected ? .semibold : .regular))
                    .foregroundStyle(selected ? Color.whisper : Color.primary).lineLimit(1)
                Spacer(minLength: 0)
                if item == .privacy && model.privateMode {
                    Image(systemName: "lock.fill").font(.caption).foregroundStyle(.secondary)
                }
            }.padding(.horizontal, 11).frame(height: compact ? 30 : 34)
                .background(
                    selected ? Color.selectedRow : hover == item ? Color.quiet : .clear,
                    in: RoundedRectangle(cornerRadius: 10, style: .continuous)
                )
                .overlay(alignment: .leading) {
                    if selected {
                        Capsule().fill(Color.whisper).frame(width: 3, height: 17).padding(.leading, 3)
                            .accessibilityHidden(true).allowsHitTesting(false)
                    }
                }
                .contentShape(Rectangle())
        }.buttonStyle(.plain)
            .accessibilityLabel(spokenLabel(item))
            .accessibilityRemoveTraits(selected ? [] : .isSelected)
            .accessibilityAddTraits(selected ? .isSelected : [])
            .onHover { over in if over { hover = item } else if hover == item { hover = nil } }
    }
}

private struct DraftReview: View {
    @EnvironmentObject private var model: AppModel
    let draft: Draft
    @UIState private var text: String

    init(draft: Draft) {
        self.draft = draft
        _text = UIState(wrappedValue: draft.text)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("Diktat prüfen").font(.title2.bold())
                Spacer()
                Text(draft.expires, style: .timer).monospacedDigit().foregroundStyle(.secondary)
            }
            if !draft.message.isEmpty { HelpLine(draft.message, icon: "exclamationmark.triangle") }
            if !draft.raw.isEmpty && draft.raw != draft.text {
                DisclosureGroup("Original vergleichen") {
                    ScrollView {
                        Text(draft.raw).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .frame(maxHeight: 110)
                    Button("Original übernehmen") { text = draft.raw }
                }.disclosureGroupStyle(DetailButton())
            }
            TextEditor(text: $text).font(.system(size: 15)).lineSpacing(3)
                .scrollContentBackground(.hidden).padding(9)
                .background(Color.surface, in: RoundedRectangle(cornerRadius: 10))
                .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.edge))
                .frame(height: 170)
            HStack {
                Button("Verwerfen", role: .destructive) { model.forgetDraft(draft.id) }
                Spacer()
                Button("Zurück") { model.replaceDraft(draft.id, with: text, chooseTarget: false) }
                    .keyboardShortcut(.cancelAction)
                    .help("Änderungen bis zum Ablauf dieses Entwurfs behalten")
                Button("Ziel wählen") { model.replaceDraft(draft.id, with: text) }.buttonStyle(PrimaryButton())
                    .disabled(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }.padding(24).frame(width: 520)
    }
}
