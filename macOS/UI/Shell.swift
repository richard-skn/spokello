import SwiftUI

/// Use the same AppKit frame for the shipping window and the visual checks.
@MainActor
func makeSpokelloWindow(size: NSSize, content: some View) -> NSWindow {
    let window = NSWindow(
        contentRect: NSRect(origin: .zero, size: size),
        styleMask: [.titled, .resizable, .closable, .miniaturizable, .fullSizeContentView], backing: .buffered,
        defer: false)
    window.title = "Spokello"
    window.titleVisibility = .hidden
    window.titlebarAppearsTransparent = true
    window.titlebarSeparatorStyle = .none
    // Match the native toolbar row in DevWindow throughout setup and the workspace.
    window.toolbarStyle = .unified
    window.toolbar = NSToolbar()
    window.isMovableByWindowBackground = true
    window.isReleasedWhenClosed = false
    window.isRestorable = false
    window.isOpaque = false
    window.backgroundColor = .clear
    let host = NSHostingView(rootView: content.frame(minWidth: 858, minHeight: 575))
    // The layout already includes the title bar. Keep the minimum for the entire window.
    host.safeAreaRegions = []
    host.sizingOptions = [.minSize]
    window.contentView = host
    window.center()
    return window
}

struct RootView: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        WindowContent(session: SetupSession(model: model))
    }
}

struct WindowContent: View {
    @StateObject var session: SetupSession
    @EnvironmentObject private var model: AppModel
    @Environment(\.reduceEffectsMotion) private var reduced

    var body: some View {
        let guided = model.setup && !session.original && model.startupError.isEmpty
        let opening = session.openingOverview
        let immediate = reduced || model.isLocked || session.original || (ControlMotion.keyboard && !opening)
        let transition = opening ? Animation.timingCurve(0.32, 0.12, 0.2, 1, duration: 0.38) : ControlMotion.reveal
        ZStack(alignment: .bottom) {
            if guided {
                SetupFrame(session: session, step: session.step)
                    .transition(.opacity).zIndex(1)
                GuidedSetup(session: session, step: session.step)
                    .transition(SetupExit(session: session)).zIndex(1)
            } else {
                workspace
                    .transition(
                        .asymmetric(insertion: opening ? .move(edge: .bottom) : .identity, removal: .identity)
                    )
                    .zIndex(opening ? 2 : 0)
                    #if SPOKELLO_DEV
                        .overlay(alignment: .topTrailing) {
                            Text("Spokello Dev · " + tr("Vorschau")).font(.caption.weight(.medium))
                            .foregroundStyle(Color.supportingText)
                            .padding(.trailing, 22).padding(.top, 10).allowsHitTesting(false)
                        }
                    #endif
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
                .padding(.bottom, model.setup ? 112 : 22)
                .transition(.opacity).zIndex(3)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.page)
        .animation(immediate ? nil : transition, value: guided)
        .protectedWhileLocked(model.isLocked)
        .environment(\.locale, AppLanguage.locale)
        .tint(Color.whisper).ignoresSafeArea()
        .animation(reduced ? nil : .easeOut(duration: 0.14), value: model.notice?.id)
        .sheet(item: $model.issuePreview) { issue in
            IssueReportView(issue: issue)
        }
        .sheet(isPresented: $model.showingDiagnosticLog) {
            DiagnosticLogView()
        }
        .sheet(item: $model.reviewDraft) { draft in
            DraftReview(draft: draft)
                .protectedWhileLocked(model.isLocked)
                .interactiveDismissDisabled()
        }
    }

    @ViewBuilder private var workspace: some View {
        if !model.startupError.isEmpty {
            VStack(spacing: 16) {
                Wordmark()
                EmptyMessage(
                    icon: "exclamationmark.triangle", title: tr("Der lokale Speicher ist nicht erreichbar"),
                    hint: model.startupError)
                Button(tr("Spokello beenden")) { NSApp.terminate(nil) }.controlSize(.large)
            }.frame(maxWidth: .infinity, maxHeight: .infinity).background(Color.page)
        } else if model.setup {
            #if SPOKELLO_DEV
                SetupView()
            #endif
        } else {
            HStack(spacing: 0) {
                Sidebar()
                page.accessibilityElement(children: .contain).accessibilityLabel(
                    AppLanguage.localized(model.selected.rawValue)
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .incomingContent(model.selected)
                .padding(.top, 36)
            }
            .background(Color.page)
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
    @Environment(\.reduceEffectsMotion) private var reduced
    @Namespace private var highlight

    var body: some View {
        GeometryReader { bounds in
            navigation(compact: bounds.size.height < 650)
        }
        .frame(width: 196).modifier(NavigationSurface()).padding(5)
    }

    private func brand(compact: Bool) -> some View {
        // 28 pt for the native controls inside the glass, then 25 pt to the wordmark.
        Wordmark(size: 16.5, continuous: true).padding(.top, 53)
    }

    private func navigation(compact: Bool) -> some View {
        let downloading = !model.busy && model.local.downloading != nil
        let completed = !model.busy && model.notice?.downloadedModel != nil
        return VStack(alignment: .leading, spacing: 0) {
            brand(compact: compact).padding(.horizontal, 10).padding(.bottom, compact ? 16 : 25)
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
                } else if !model.permissionsReady {
                    model.navigate(.general)
                } else if !model.shortcutsReady {
                    model.navigate(.shortcuts)
                } else if !model.speechReady || model.expiredProvider == model.prefs.provider {
                    model.navigate(.account)
                } else if !model.microphoneAvailable {
                    model.navigate(.audio)
                } else if model.privateMode {
                    model.navigate(.privacy)
                } else {
                    model.navigate(.audio)
                }
            } label: {
                HStack(spacing: 10) {
                    statusMark(downloading: downloading, completed: completed)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(model.status).font(.system(size: 12.5, weight: .medium))
                        Text(
                            model.prefs.isLocal
                                ? tr("Lokal · ") + SpeechCatalog.title(model.prefs.batchModel).capitalized
                                : (model.prefs.liveEnabled ? tr("Live-Transkription") : tr("Nach dem Diktat"))
                        )
                        .font(.system(size: 11)).foregroundStyle(Color.supportingText)
                    }
                    .lineLimit(1).minimumScaleFactor(0.85)
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle()).padding(.leading, 7).padding(.trailing, 12).padding(.vertical, 15)
            }
            .buttonStyle(.plain)
            .accessibilityValue(downloading ? tr("Download · {0}", model.local.downloadStatus) : "")
            .help(tr("Status und zugehörige Einstellungen")).padding(.bottom, 5)
        }.padding(.horizontal, 11)
    }

    private func statusMark(downloading: Bool, completed: Bool) -> some View {
        ZStack {
            if downloading {
                Circle().stroke(Color.supportingText.opacity(0.32), lineWidth: 1.5)
                Circle().trim(from: 0, to: model.local.progress)
                    .stroke(style: StrokeStyle(lineWidth: 1.8, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .animation(reduced ? nil : .linear(duration: 0.32), value: model.local.progress)
                Image(systemName: "arrow.down").font(.system(size: 10, weight: .semibold))
            } else if completed {
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 17, weight: .medium)).foregroundStyle(.green)
                    .transition(.scale(scale: 0.55).combined(with: .opacity))
            } else {
                Circle().fill(model.busy ? Color.whisper : model.ready ? Color.green : Color.orange)
                    .frame(width: 8, height: 8)
            }
        }
        .foregroundStyle(Color.supportingText)
        .frame(width: 16, height: 16)
        .frame(width: 18, height: 18)
        .animation(
            reduced ? nil : completed ? .spring(duration: 0.34, bounce: 0.22) : ControlMotion.reveal, value: completed
        )
        .accessibilityHidden(true)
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
                .help(
                    model.canRestartForUpdate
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
                            Text(verbatim: draft.raw).textSelection(.enabled).frame(
                                maxWidth: .infinity, alignment: .leading)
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
