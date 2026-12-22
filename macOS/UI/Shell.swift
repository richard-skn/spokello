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
                        icon: "exclamationmark.triangle", title: tr("Der lokale Speicher ist nicht erreichbar"),
                        hint: model.startupError)
                    Button(tr("Spokello beenden")) { NSApp.terminate(nil) }.controlSize(.large)
                }.frame(maxWidth: .infinity, maxHeight: .infinity).background(Color.page)
            } else if model.setup {
                SetupView()
            } else {
                HStack(spacing: 0) {
                    Sidebar()
                    Rectangle().fill(Color.edge).frame(width: 1).background(Color.page).accessibilityHidden(true)
                    VStack(spacing: 0) {
                        page.accessibilityElement(children: .contain).accessibilityLabel(
                            AppLanguage.localized(model.selected.rawValue)
                        )
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                        .incomingContent(model.selected)
                    }.padding(.top, 36).background(WorkspaceMaterial(role: .content))
                }
            }
            if let notice = model.notice {
                HStack(spacing: 11) {
                    Image(systemName: notice.error ? "exclamationmark.circle.fill" : "checkmark.circle.fill")
                        .font(.system(size: 16)).foregroundStyle(notice.error ? Color.orange : Color.green)
                        .accessibilityHidden(true)
                    let message = Text(notice.text).font(.system(size: 13, weight: .medium)).lineSpacing(2)
                    ViewThatFits(in: .horizontal) {
                        message.fixedSize()
                        message.fixedSize(horizontal: false, vertical: true).frame(maxWidth: 440, alignment: .leading)
                    }
                    if let issue = model.lastIssue, notice.issueID == issue.id {
                        Text(verbatim: issue.code).font(.system(size: 11.5, design: .monospaced))
                            .foregroundStyle(Color.supportingText).fixedSize()
                        Button(tr("Fehler melden …")) {
                            guard model.lastIssue?.id == issue.id else { return }
                            model.previewIssue()
                        }
                        .buttonStyle(TextAction()).disabled(!model.canPreviewIssue)
                    }
                    Button {
                        model.notice = nil
                    } label: {
                        Image(systemName: "xmark").font(.system(size: 11, weight: .semibold))
                    }
                    .buttonStyle(.plain).accessibilityLabel(tr("Schließen"))
                }
                .padding(.horizontal, 15).padding(.vertical, 12)
                .background(.thickMaterial, in: RoundedRectangle(cornerRadius: 15, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 15, style: .continuous).stroke(Color.edge))
                .shadow(color: .black.opacity(0.12), radius: 15, y: 4)
                .frame(maxWidth: 760)
                .padding(.bottom, model.setup ? 78 : 22)
                .transition(.opacity)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .protectedWhileLocked(model.isLocked)
        .environment(\.locale, AppLanguage.locale)
        .tint(Color.whisper).ignoresSafeArea()
        .animation(reduced ? nil : .easeOut(duration: 0.14), value: model.notice?.id)
        .sheet(item: $model.issuePreview) { issue in
            IssueReportView(issue: issue)
        }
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
        case .dictionary: DictionaryPage()
        case .shortcuts: ShortcutSettings()
        case .audio: AudioSettings()
        case .account: AccountPage()
        case .privacy: PrivacyPage()
        case .general: GeneralPage()
        }
    }
}

private struct Sidebar: View {
    @EnvironmentObject private var model: AppModel
    @UIState private var hover: SectionID?
    @Environment(\.accessibilityReduceMotion) private var reduced
    @Namespace private var highlight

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
                            Text(tr("Einstellungen")).font(.system(size: 11.5, weight: .semibold)).foregroundStyle(
                                Color.supportingText
                            )
                            .padding(.leading, 11).padding(.top, compact ? 12 : 23).padding(.bottom, 4)
                        }
                        row(item, compact: compact)
                    }
                }
                .animation(reduced || ControlMotion.keyboard ? nil : ControlMotion.selection, value: model.selected)
                .padding(.horizontal, 2)
            }
            SidebarUpdate()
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
                    model.navigate(.general)
                } else if !model.microphoneAvailable {
                    model.navigate(.audio)
                } else if !model.granted {
                    model.navigate(.general)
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
                                ? tr("Lokal · ") + SpeechCatalog.title(model.prefs.batchModel).capitalized
                                : (model.prefs.liveEnabled ? tr("Live-Transkription") : tr("Nach dem Diktat"))
                        )
                        .font(.system(size: 11)).foregroundStyle(Color.supportingText)
                    }
                    Spacer()
                }.contentShape(Rectangle()).padding(.horizontal, 12).padding(.vertical, 15)
            }.buttonStyle(.plain).help(tr("Status und zugehörige Einstellungen")).padding(.bottom, 5)
        }.padding(.horizontal, 11)
    }

    private func spokenLabel(_ item: SectionID) -> String {
        switch item {
        case .general where !model.permissionsReady: return tr("Allgemein, Zugriff fehlt")
        case .privacy where model.privateMode: return tr("Datenschutz, Privatmodus aktiv")
        default: return AppLanguage.localized(item.rawValue)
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
                        if item == .general && !model.permissionsReady {
                            Image(systemName: "exclamationmark.circle.fill").font(.system(size: 11))
                                .symbolRenderingMode(.palette).foregroundStyle(.white, .orange)
                                .background(Color.navigation, in: Circle()).offset(x: 4, y: -4)
                        }
                    }
                    .accessibilityHidden(true)
                Text(AppLanguage.localized(item.rawValue)).font(
                    .system(size: 13.5, weight: selected ? .semibold : .regular)
                )
                .foregroundStyle(selected ? Color.whisper : Color.primary).lineLimit(1).minimumScaleFactor(0.82)
                Spacer(minLength: 0)
                if item == .privacy && model.privateMode {
                    Image(systemName: "lock.fill").font(.caption).foregroundStyle(.secondary)
                }
            }.padding(.horizontal, 11).frame(height: compact ? 30 : 34)
                .background {
                    let shape = RoundedRectangle(cornerRadius: 10, style: .continuous)
                    if selected {
                        shape.fill(Color.selectedRow)
                            .matchedGeometryEffect(id: "navigation", in: highlight)
                            .transition(.identity)
                    } else {
                        shape.fill(hover == item ? Color.quiet : Color.clear)
                            .animation(reduced ? nil : ControlMotion.press, value: hover == item)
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

private struct SidebarUpdate: View {
    @EnvironmentObject private var model: AppModel
    @ObservedObject private var updates = MacUpdates.shared

    var body: some View {
        if let version = updates.readyVersion {
            VStack(alignment: .leading, spacing: 7) {
                Label(tr("Update {0} bereit", version), systemImage: "arrow.down.circle.fill")
                    .font(.system(size: 12, weight: .medium)).foregroundStyle(Color.supportingText)
                Button(action: updates.restart) {
                    Text(tr("Jetzt neu starten")).frame(maxWidth: .infinity)
                }
                .buttonStyle(PrimaryButton())
                .disabled(!model.canRestartForUpdate)
                .help(model.canRestartForUpdate
                    ? tr("Update installieren und Spokello neu starten")
                    : tr("Bitte schließe die laufende Arbeit zuerst ab."))
            }
            .padding(.horizontal, 5).padding(.top, 8)
        }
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
                Text(tr("Diktat prüfen")).font(.title2.bold())
                Spacer()
                Text(draft.expires, style: .timer).monospacedDigit().foregroundStyle(.secondary)
            }
            if !draft.message.isEmpty { HelpLine(draft.message, icon: "exclamationmark.triangle") }
            if !draft.raw.isEmpty && draft.raw != text {
                ScrollView {
                    VStack(alignment: .leading, spacing: 10) {
                        WordingChanges(original: draft.raw, text: text, editing: true)
                        DisclosureGroup(tr("Vollständiges Original")) {
                            Text(verbatim: draft.raw).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading)
                        }.disclosureGroupStyle(DetailButton())
                    }
                }.frame(maxHeight: 132).padding(10).panelSurface(radius: 10)
                Button(tr("Original übernehmen")) { text = draft.raw }.buttonStyle(TextAction())
            } else if !draft.raw.isEmpty && draft.raw != draft.text {
                Button(tr("Vorschlag anzeigen")) { text = draft.text }.buttonStyle(TextAction())
            }
            TextEditor(text: $text).font(.system(size: 15)).lineSpacing(3)
                .scrollContentBackground(.hidden).padding(9)
                .background(Color.surface, in: RoundedRectangle(cornerRadius: 10))
                .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.edge))
                .frame(height: 170)
            HStack {
                Button(tr("Verwerfen"), role: .destructive) { model.forgetDraft(draft.id) }
                Spacer()
                Button(tr("Zurück")) { model.replaceDraft(draft.id, with: text, chooseTarget: false) }
                    .keyboardShortcut(.cancelAction)
                    .help(tr("Änderungen bis zum Ablauf dieses Entwurfs behalten"))
                Button(tr("Ziel wählen")) { model.replaceDraft(draft.id, with: text) }.buttonStyle(PrimaryButton())
                    .disabled(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }.padding(24).frame(width: 520)
    }
}
