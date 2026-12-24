import SwiftUI

extension SetupSession {
    var selectedLocal: LocalModel? { model.local.rows.first { $0.id == model.prefs.batchModel } }

    var missing: SetupStep? {
        if !model.permissionsReady { return .permissions }
        if !speechReady { return .configuration }
        return nil
    }

    func advance() {
        guard !navigationBlocked, model.setup else { return }
        switch step {
        case .language: go(.recognition)
        case .recognition: go(.permissions)
        case .permissions:
            if model.permissionTask != nil {
                model.stopPermissionSetup()
            } else if !model.hasMic {
                model.microphoneAccess(test: false)
            } else if !model.permissionsReady {
                model.setUpDictation()
            } else {
                go(.configuration)
            }
        case .configuration:
            if !speechReady {
                if model.prefs.isLocal {
                    guard let selectedLocal else { return }
                    if selectedLocal.installed {
                        model.checkLocalModel(selectedLocal.id)
                    } else {
                        model.changeLocalModel(selectedLocal, remove: false)
                    }
                } else {
                    #if SPOKELLO_DEV
                        if model.isolated { model.storedProviders.insert(model.prefs.provider) }
                    #endif
                }
            }
            if speechReady { go(.practice) }
        case .practice: go(missing ?? .finish)
        case .finish:
            if let missing { go(missing) } else { model.dismissSetup() }
        }
    }

    func back() {
        let order = SetupStep.allCases
        guard let index = order.firstIndex(of: step), index > 0 else { return }
        go(order[index - 1])
    }

    func setUpLater() {
        guard !navigationBlocked else { return }
        // Reopening setup must never unconfigure an existing profile.
        model.navigate(.home)
    }
}

/// Stay aligned with the native title bar while the setup task moves up.
struct SetupFrame: View {
    static let header: CGFloat = 85
    static let footer: CGFloat = 46
    private static let version = Bundle.main.infoDictionary?.string("CFBundleShortVersionString")
    @EnvironmentObject private var model: AppModel
    @Environment(\.colorScheme) private var scheme
    @Environment(\.colorSchemeContrast) private var contrast
    @ObservedObject var session: SetupSession
    let step: SetupStep

    var body: some View {
        VStack(spacing: 0) {
            navigation
            Spacer(minLength: 0)
            HStack(alignment: .firstTextBaseline) {
                #if SPOKELLO_DEV
                    Label("Spokello Dev · " + tr("Vorschau"), systemImage: "hammer")
                        .font(.system(size: 12, weight: .medium))
                #endif
                Spacer()
                if let version = Self.version, !version.isEmpty {
                    let ink = scheme == .dark ? 0.67 : 0.82
                    Text(verbatim: "v\(version)")
                        .font(.system(size: 11, weight: .medium)).monospacedDigit()
                        .foregroundStyle(Color.supportingText.opacity(contrast == .increased ? 1 : ink))
                        .accessibilityLabel(Text(verbatim: "Spokello \(version)"))
                        .accessibilityIdentifier("setup.version")
                }
            }
            .foregroundStyle(Color.supportingText)
            .padding(.horizontal, 25).frame(height: Self.footer)
        }
        .background(SetupBackdrop())
        .allowsHitTesting(model.setup)
        .accessibilityHidden(!model.setup)
    }

    private var navigation: some View {
        HStack {
            if step != .language {
                Button(action: session.back) {
                    Image(systemName: "chevron.left")
                }
                .buttonStyle(SetupNavigationButton(iconOnly: true)).keyboardShortcut("[", modifiers: .command)
                .accessibilityLabel(tr("Zurück")).help(tr("Zurück"))
                .accessibilityIdentifier("setup.back")
            }
            Spacer()
            if step != .finish || session.missing != nil {
                Button(tr("Später einrichten"), action: session.setUpLater)
                    .buttonStyle(SetupNavigationButton())
                    .help(tr("Du kannst die Einrichtung später unter „Allgemein“ erneut öffnen."))
                    .accessibilityIdentifier("setup.later")
            }
        }.frame(height: 40).padding(.horizontal, 24).frame(height: Self.header, alignment: .bottom)
            .disabled(session.navigationBlocked)
    }
}

struct GuidedSetup: View {
    @ObservedObject var session: SetupSession
    // Keep the outgoing page stable when dismissSetup resets the saved step to zero.
    let step: SetupStep
    @EnvironmentObject private var model: AppModel
    @Environment(\.reduceEffectsMotion) private var reduced
    @UIState private var showHelp = false
    @UIState private var options = false
    @UIState private var replay = 0
    #if !SPOKELLO_DEV
        @UIState private var key = ""
        @FocusState private var enteringKey: Bool
    #endif

    @Environment(\.scenePhase) private var scenePhase
    @GestureState private var dragging = false

    private var gesture: GestureStyle { model.prefs.exerciseKey.customStyle ?? model.prefs.activeStyle }

    private var motion: Animation? {
        reduced || ControlMotion.keyboard ? nil : .smooth(duration: 0.28)
    }

    var body: some View {
        VStack(spacing: 0) {
            GeometryReader { proxy in
                ZStack {
                    page(step, height: proxy.size.height)
                        .offset(x: reduced ? 0 : session.pull)
                        .opacity(reduced ? 1 : 1 - abs(session.pull) / 420)
                        .id(step)
                        .transition(SetupPageTurn(session: session, page: step))
                }
                .animation(motion, value: step)
                .contentShape(Rectangle())
                .gesture(mouseSwipe)
            }
            Button(action: proceed) {
                Text(actionTitle).font(.system(size: 14, weight: .semibold))
                    .frame(minWidth: 150, minHeight: 44)
                    .contentTransition(.opacity)
                    .animation(reduced || ControlMotion.keyboard ? nil : ControlMotion.reveal, value: actionTitle)
            }
            .buttonStyle(PrimaryButton()).keyboardShortcut(.defaultAction)
            .disabled(actionDisabled)
            .accessibilityIdentifier("setup.continue")
            .padding(.top, 16).padding(.bottom, 16)
        }
        .frame(maxHeight: options || showHelp ? .infinity : 482)
        .frame(maxHeight: .infinity)
        .padding(.top, SetupFrame.header).padding(.bottom, SetupFrame.footer)
        .background { TrackpadNavigation(session: session).allowsHitTesting(false) }
        .onChange(of: scenePhase) { _, phase in
            if phase != .active { session.release() }
        }
        .onChange(of: dragging) { _, active in
            if !active && session.pull != 0 { session.release() }
        }
        .onDisappear {
            if session.pull != 0 { session.pull = 0 }
            clearKey()
        }
        .onChange(of: model.keyFieldID) { _, _ in clearKey() }
        .onChange(of: model.isLocked) { _, locked in if locked { clearKey() } }
        .onChange(of: step) { _, _ in
            options = false
            showHelp = false
            clearKey()
        }
    }

    private func page(_ page: SetupStep, height: CGFloat) -> some View {
        ScrollView {
            VStack(spacing: height < 400 ? 16 : 23) {
                switch page {
                case .language: welcome
                case .recognition: recognition
                case .permissions: permissions
                case .configuration: configuration
                case .practice: practice
                case .finish: finish
                }
            }
            .frame(maxWidth: 480).padding(.horizontal, 28).padding(.vertical, 12)
            .frame(maxWidth: .infinity, minHeight: height)
        }
        .scrollBounceBehavior(.basedOnSize)
        .id(model.prefs.interfaceLanguage)
    }

    private var mouseSwipe: some Gesture {
        DragGesture(minimumDistance: 12, coordinateSpace: .global)
            .updating($dragging) { _, active, _ in active = true }
            .onChanged { value in
                let delta = value.translation
                guard abs(delta.width) > abs(delta.height) * 1.35 else { return }
                session.drag(delta.width)
            }
            .onEnded { value in
                let delta = value.translation
                guard abs(delta.width) > abs(delta.height) * 1.35 else {
                    session.release()
                    return
                }
                session.release(delta.width, projected: value.predictedEndTranslation.width)
            }
    }

    private func clearKey() {
        #if !SPOKELLO_DEV
            key = ""
            enteringKey = false
        #endif
    }

    private var actionDisabled: Bool {
        if session.navigationBlocked || model.metering { return true }
        if step == .permissions { return model.micPermission == .restricted }
        guard step == .configuration, !session.speechReady else { return false }
        if model.prefs.isLocal {
            guard let item = session.selectedLocal else { return true }
            return !model.local.runtime || model.local.checking.contains(item.id)
        }
        #if SPOKELLO_DEV
            return false
        #else
            return key.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        #endif
    }

    private func proceed() {
        guard step == session.step, !actionDisabled else { return }
        #if !SPOKELLO_DEV
            if step == .configuration && !model.prefs.isLocal && !session.speechReady {
                model.checkKey(key, for: model.prefs.batchModel)
                clearKey()
                return
            }
        #endif
        session.advance()
    }

    private var actionTitle: String {
        switch step {
        case .permissions where model.permissionTask != nil: return tr("Abbrechen")
        case .permissions where model.micPermission == .denied: return tr("Einstellungen öffnen")
        case .permissions where !model.hasMic: return tr("Mikrofon erlauben")
        case .permissions where !model.insertionReady: return tr("Einfügen erlauben")
        case .permissions where !model.permissionsReady: return tr("Kürzel erlauben")
        case .configuration where model.keyBusy: return tr("Zugang wird geprüft …")
        case .configuration where model.local.downloading != nil: return model.local.downloadStatus
        case .configuration where !session.speechReady:
            if model.prefs.isLocal && session.selectedLocal?.installed == true { return tr("Modell prüfen") }
            return model.prefs.isLocal ? tr("Laden & nutzen") : tr("Verbinden")
        case .practice, .finish:
            if let missing = session.missing {
                if missing == .permissions { return tr("Berechtigungen") }
                return model.prefs.isLocal ? tr("Modell wählen") : tr("Schlüssel einrichten")
            }
            return step == .finish ? tr("Spokello öffnen") : tr("Weiter")
        default: return tr("Weiter")
        }
    }

    private func title(_ text: String, _ hint: String = "") -> some View {
        VStack(spacing: 10) {
            Text(text).font(.system(size: 31, weight: .bold)).tracking(-0.8)
                .accessibilityAddTraits(.isHeader)
            if !hint.isEmpty {
                Text(hint).font(.system(size: 15)).foregroundStyle(Color.supportingText)
                    .lineSpacing(3).frame(maxWidth: 450)
            }
        }.multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
    }

    @ViewBuilder private var welcome: some View {
        SpokelloMark(size: 92, animated: false, continuous: true)
            .frame(width: 466, height: 116)
            .allowsHitTesting(false).accessibilityHidden(true)
        title(tr("Schreib mit deiner Stimme"))
        ExampleSentence(replay: $replay)
        HStack(spacing: 11) {
            Image(systemName: "globe").font(.system(size: 16)).foregroundStyle(Color.whisper)
                .accessibilityHidden(true)
            Text(tr("Sprache der App")).font(.system(size: 14, weight: .medium))
            Spacer()
            AppLanguageMenu(width: 200)
        }.frame(width: 414).padding(.top, 8)
    }

    @ViewBuilder private var recognition: some View {
        title(tr("Wo wird dein Diktat verarbeitet?"), tr("Du kannst diese Auswahl später ändern."))
        PanelGroup {
            destination(
                true, tr("Auf diesem Mac"), tr("Nach dem Download kannst du offline diktieren."), "laptopcomputer")
            FineLine()
            destination(
                false, tr("Bei einem Anbieter"),
                tr("Der Dienst erhält deinen Ton. Es können Kosten entstehen."), "cloud")
        }
        PanelGroup { LanguageControl(title: tr("Diktatsprache")) }
    }

    private func destination(_ onMac: Bool, _ name: String, _ detail: String, _ icon: String) -> some View {
        let chosen = onMac == model.prefs.isLocal
        return Button {
            model.prefs.setLocal(onMac)
        } label: {
            HStack(spacing: 15) {
                Image(systemName: icon).font(.system(size: 22)).foregroundStyle(Color.whisper).frame(width: 30)
                VStack(alignment: .leading, spacing: 5) {
                    Text(name).font(.system(size: 15, weight: .semibold))
                    Text(detail).foregroundStyle(Color.supportingText).lineSpacing(2)
                        .fixedSize(horizontal: false, vertical: true)
                }.frame(maxWidth: .infinity, alignment: .leading)
                Image(systemName: chosen ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 19)).foregroundStyle(chosen ? Color.whisper : Color.secondary)
                    .contentTransition(.symbolEffect(.replace))
                    .animation(reduced ? nil : ControlMotion.selection, value: chosen)
            }
            .padding(18).contentShape(Rectangle())
        }
        .buttonStyle(.plain).accessibilityElement(children: .combine)
        .accessibilityAddTraits(chosen ? .isSelected : [])
    }

    @ViewBuilder private var permissions: some View {
        #if SPOKELLO_DEV
            title(tr("Was darf Spokello?"), tr("In der Vorschau bleiben deine Mac-Einstellungen unverändert."))
        #else
            title(
                tr("Was darf Spokello?"),
                model.permissionsReady ? "" : tr("Bestätige die fehlenden Freigaben direkt in macOS."))
        #endif
        PanelGroup {
            accessRow(tr("Mikrofon"), tr("Damit Spokello deine Stimme hören kann."), "mic", model.hasMic)
            if model.needsInsertion {
                FineLine()
                accessRow(
                    tr("Text einfügen"), tr("Damit dein Text in der gewählten App erscheint."), "text.cursor",
                    model.insertionReady)
            } else if model.needsInputAccess {
                FineLine()
                accessRow(
                    tr("Eingabeüberwachung"), tr("Damit Spokello dein Kürzel erkennt."), "keyboard", model.inputAccess
                )
            }
        }
        .task {
            guard !model.isolated else { return }
            while !Task.isCancelled, model.setup, model.prefs.step == 1 {
                if model.permissionTask == nil { model.refreshPermissions() }
                do { try await Task.sleep(for: .seconds(2)) } catch { return }
            }
        }
        if model.micPermission == .restricted {
            HelpLine(tr("Mikrofonzugriff auf diesem Mac eingeschränkt"), icon: "lock")
        }
        if model.needsInsertion && !model.insertionReady {
            DisclosureGroup(tr("Hilfe beim Einfügen"), isExpanded: $showHelp) {
                InsertionSteps(guide: .current, selectingApps: model.granted)
                    .frame(maxWidth: .infinity, alignment: .leading).padding(.vertical, 12)
            }.padding(.horizontal, 12)
        }
        if model.permissionsReady {
            Label(tr("Die benötigten Freigaben sind aktiv."), systemImage: "checkmark.circle")
                .foregroundStyle(Color.supportingText)
        }
    }

    private func accessRow(_ name: String, _ hint: String, _ symbol: String, _ allowed: Bool) -> some View {
        PreferenceRow(name, hint, icon: symbol) {
            Label(allowed ? tr("Erlaubt") : tr("Offen"), systemImage: allowed ? "checkmark.circle.fill" : "circle")
                .foregroundStyle(allowed ? Color.whisper : Color.supportingText)
                .contentTransition(.opacity).animation(reduced ? nil : ControlMotion.reveal, value: allowed)
        }
    }

    @ViewBuilder private var configuration: some View {
        if model.prefs.isLocal {
            #if SPOKELLO_DEV
                title(
                    tr("Lokales Modell wählen"),
                    tr("Das Modell bleibt auf deinem Mac. Die Vorschau lädt keine Datei."))
            #else
                title(tr("Lokales Modell wählen"), tr("Nach dem Download kannst du offline diktieren."))
            #endif
            PanelGroup {
                PreferenceRow(tr("Sprachmodell"), icon: "waveform") {
                    let name = session.selectedLocal.map { "\($0.name) · \($0.size)" } ?? tr("Modell wählen")
                    SettingMenu(tr("Sprachmodell"), name, width: 262) {
                        Picker(tr("Sprachmodell"), selection: modelChoice) {
                            ForEach(model.local.rows.filter { $0.featured || $0.id == model.prefs.batchModel }) {
                                item in
                                Text("\(item.name) · \(item.size)").tag(item.id)
                            }
                        }.pickerStyle(.inline)
                    }
                }
            }
            .disabled(model.local.operation != nil)
            if model.local.downloading != nil {
                HStack {
                    ProgressView(value: model.local.progress).progressViewStyle(.linear)
                        .accessibilityLabel(model.local.downloadStatus)
                    Button(tr("Abbrechen")) { model.stopDownload() }.disabled(model.local.shouldStop)
                }
            } else if !model.local.error.isEmpty {
                HelpLine(model.local.error, icon: "exclamationmark.triangle")
            } else if !model.local.runtime {
                HelpLine(tr("Die lokale Erkennung fehlt."), icon: "exclamationmark.triangle")
            } else if let item = session.selectedLocal {
                if model.local.checking.contains(item.id) {
                    ProgressView(tr("Wird geprüft …")).controlSize(.small)
                } else {
                    Label(
                        session.speechReady ? tr("Bereit") : model.local.capacity.advice(item),
                        systemImage: session.speechReady ? "checkmark.circle.fill" : "info.circle"
                    ).foregroundStyle(Color.whisper)
                }
            } else {
                Text(tr("Modell prüfen")).foregroundStyle(Color.supportingText)
            }
        } else {
            #if SPOKELLO_DEV
                title(tr("Anbieter verbinden"), tr("Die Vorschau verwendet einen Beispielschlüssel."))
            #else
                title(tr("Anbieter verbinden"), tr("Der Dienst erhält deinen Ton. Es können Kosten entstehen."))
            #endif
            PanelGroup {
                PreferenceRow(tr("Anbieter"), icon: "cloud") {
                    SettingMenu(tr("Anbieter"), model.prefs.providerName, width: 244) {
                        Picker(
                            tr("Anbieter"),
                            selection: Binding(get: { model.prefs.provider }, set: { model.prefs.selectProvider($0) })
                        ) {
                            ForEach(SpeechCatalog.providers.filter { $0 != "local" }, id: \.self) { id in
                                Text(SpeechCatalog.name(id)).tag(id)
                            }
                        }.pickerStyle(.inline)
                    }
                }
                FineLine()
                PreferenceRow(tr("Sprachmodell"), icon: "waveform") {
                    SettingMenu(tr("Sprachmodell"), SpeechCatalog.title(model.prefs.batchModel), width: 244) {
                        Picker(tr("Sprachmodell"), selection: modelChoice) {
                            ForEach(providerModels, id: \.self) { id in
                                Text(verbatim: SpeechCatalog.title(id)).tag(id)
                            }
                        }.pickerStyle(.inline)
                    }
                }
                FineLine()
                PreferenceRow(tr("API-Schlüssel"), icon: "key") {
                    if session.speechReady {
                        Label(tr("Verbunden"), systemImage: "checkmark.circle.fill").foregroundStyle(Color.whisper)
                    } else {
                        #if SPOKELLO_DEV
                            Text(verbatim: "••••  ••••  ••••  ••••").font(.body.monospaced())
                                .accessibilityLabel(tr("Die Vorschau verwendet einen Beispielschlüssel."))
                                .frame(width: 244, height: 29).background(
                                    Color.quiet, in: RoundedRectangle(cornerRadius: 8))
                        #else
                            SecureField(tr("Schlüssel für {0}", model.prefs.providerName), text: $key)
                                .textFieldStyle(.plain).focused($enteringKey).onSubmit(proceed)
                                .disabled(model.isolated)
                                .padding(.horizontal, 10).frame(width: 244, height: 34)
                                .background(Color.quiet, in: RoundedRectangle(cornerRadius: 8))
                                .accessibilityLabel(tr("API-Schlüssel für {0}", model.prefs.providerName))
                                .id(model.keyFieldID)
                        #endif
                    }
                }
            }
            .disabled(model.keyBusy)
            #if !SPOKELLO_DEV
                if model.keyProvider == model.prefs.provider && !model.keyResult.isEmpty {
                    HelpLine(
                        model.keyResult, icon: model.keyProblem ? "exclamationmark.circle" : "checkmark.circle.fill")
                }
                if model.prefs.provider == "openai" && !session.speechReady {
                    Link(tr("Schlüssel erstellen"), destination: URL(string: "https://platform.openai.com/api-keys")!)
                }
            #endif
        }
    }

    private var modelChoice: Binding<String> {
        Binding(get: { model.prefs.batchModel }, set: { model.prefs.selectModel($0) })
    }

    private var providerModels: [String] {
        let ids = SpeechCatalog.models.filter { SpeechCatalog.provider($0) == model.prefs.provider }
        return ids.contains(model.prefs.batchModel) ? ids : [model.prefs.batchModel] + ids
    }

    @ViewBuilder private var practice: some View {
        if session.missing == nil {
            #if SPOKELLO_DEV
                title(tr("Dein erstes Diktat"), tr("Probiere die Tasten im Fenster aus. Dein Mikrofon bleibt aus."))
                PracticeKeyboard(shortcut: model.prefs.exerciseKey)
                Group {
                    if model.practiceActive {
                        Label(
                            gesture == .hold ? tr("Jetzt loslassen") : tr("Zum Beenden erneut klicken"),
                            systemImage: "waveform")
                    } else if model.practiceLabel.isEmpty {
                        Text(practiceHint).multilineTextAlignment(.center).padding(.horizontal, 12)
                    } else {
                        Text(ExampleSentence.sample).fontWeight(.medium)
                    }
                }.font(.system(size: 16)).foregroundStyle(Color.whisper)
                    .frame(maxWidth: .infinity, minHeight: 58).panelSurface()
            #else
                title(
                    tr("Dein erstes Diktat"),
                    tr("Lies den Satz vor oder sag etwas Eigenes. Der Text bleibt hier im Test."))
                ProbeControl()
            #endif
            DisclosureGroup(tr("Tastenkürzel und Mikrofon"), isExpanded: $options) {
                VStack(spacing: 12) {
                    ModeChooser()
                    KeyboardList(compact: true)
                    PanelGroup { MicrophoneControl() }
                }.padding(.top, 14)
            }
            .disabled(model.busy)
            .onChange(of: options) { _, open in
                if !open {
                    model.stopMeter()
                    model.endEditingKey()
                }
            }
        } else {
            title(tr("Dein erstes Diktat"), missingText)
        }
    }

    #if SPOKELLO_DEV
        private var practiceHint: String {
            switch gesture {
            case .hold: tr("Gedrückt halten und loslassen, um den Satz einzufügen.")
            case .toggle: tr("Einmal klicken zum Starten, noch einmal für den Satz.")
            case .hybrid: tr("Gedrückt halten oder doppelklicken und zum Beenden erneut klicken.")
            }
        }

    #endif

    private var missingText: String {
        if session.missing == .permissions { return tr("Zugriff fehlt") }
        return model.prefs.isLocal ? tr("Modell prüfen") : tr("Schlüssel einrichten")
    }

    @ViewBuilder private var finish: some View {
        SetupArtwork(step: 4)
        title(
            session.missing == nil ? tr("Bereit zum Diktieren") : tr("Einrichtung"),
            session.missing == nil
                ? tr(
                    "Über das Wellensymbol erreichst du Mikrofon, Bedienung und Privatmodus, auch wenn du das Fenster schließt."
                )
                : missingText)
        PanelGroup {
            PreferenceRow(tr("Privatmodus"), privacyText, icon: "hand.raised") {
                Toggle(
                    tr("Privatmodus"),
                    isOn: Binding(get: { model.privateMode }, set: { model.storage("privateMode", $0) })
                )
                .labelsHidden().toggleStyle(SpokelloSwitch()).controlSize(.small)
            }
            FineLine()
            LoginRow()
        }
    }

    private var privacyText: String {
        if model.privateMode {
            return model.prefs.isLocal
                ? tr("Keine automatische Ablage. Deine Diktate bleiben auf diesem Mac.")
                : tr(
                    "Keine automatische Ablage. Diktate werden weiterhin von {0} verarbeitet.",
                    model.prefs.providerName)
        }
        let days = model.settings.int("historyDays")
        let history =
            switch days {
            case 0: tr("Kein Textverlauf")
            case -1: tr("Textverlauf ohne Frist")
            case 1: tr("1 Tag Textverlauf")
            default: tr("{0} Tage Textverlauf", days)
            }
        let audio =
            switch model.settings.string("audioMode") {
            case "all": tr("Ton wird gespeichert")
            case "failures": tr("Ton nur bei Fehlern")
            default: tr("kein gespeicherter Ton")
            }
        return history + " · " + audio
    }
}
