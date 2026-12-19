import Foundation

extension AppModel {
    func refreshKeyStatus() {
        guard !keyBusy, !isolated, !closing, !isLocked else { return }
        let lookup = UUID()
        keyLookupID = lookup
        let model = prefs.model
        if prefs.isLocal {
            checkLocalModel(model)
            return
        }
        let secondary = !prefs.supportsLive && prefs.allowOpenAIText
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let result = Result { try Core.call("hasKey", ["model": model]) as? Bool == true }
            let textKey = secondary && (try? Core.call("hasKey", ["model": "gpt-transcribe"]) as? Bool) == true
            DispatchQueue.main.async {
                guard let self, self.keyLookupID == lookup, !self.keyBusy, !self.closing, !self.isLocked else {
                    return
                }
                switch result {
                case .success(let found):
                    self.extraKeyPresent = textKey
                    self.keyPresent = found
                    if secondary && !textKey {
                        self.prefs.allowOpenAIText = false
                        self.report(
                            "Für die zusätzliche Korrektur zuerst bei OpenAI einen Schlüssel hinterlegen oder den Schlüsselbund entsperren.",
                            error: true)
                    }
                case .failure(let error):
                    self.keyPresent = false
                    self.showError(error)
                }
                self.refreshMenu()
            }
        }
    }

    func checkKey(_ candidate: String? = nil, textModel: Bool = false) {
        guard !keyBusy, !busy, !transformBusy, !isLocked, !closing, !isolated else { return }
        keyLookupID = UUID()
        guard !prefs.isLocal else { return }
        let model = textModel ? prefs.textModel : prefs.model
        let provider = SpeechCatalog.provider(model)
        guard !textModel || (provider == "openai" && candidate == nil && canEditText) else { return }
        keyBusy = true
        keyResult = ""
        let start = ProcessInfo.processInfo.systemUptime
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let result = Result {
                if let candidate {
                    try Core.validateAndSave(candidate, model: model)
                } else {
                    try Core.call("checkKey", ["model": model])
                }
            }
            let ms = Int((ProcessInfo.processInfo.systemUptime - start) * 1000)
            DispatchQueue.main.async {
                guard let self else { return }
                self.keyBusy = false
                guard !self.closing, !self.isLocked, model == (textModel ? self.prefs.textModel : self.prefs.model)
                else {
                    self.refreshKeyStatus()
                    return
                }
                switch result {
                case .success:
                    if !textModel { self.keyPresent = true }
                    if candidate != nil { self.clearProbe() }
                    self.keyProblem = false
                    let checked =
                        SpeechCatalog.verifiesModel(provider)
                        ? SpeechCatalog.title(model) : SpeechCatalog.name(provider)
                    let success = provider == "elevenlabs" ? "Modellliste abgerufen" : "\(checked) erreichbar"
                    self.keyResult = "\(success) · \(ms) ms" + (candidate != nil ? " · Schlüssel gesichert" : "")
                    if !self.prefs.supportsLive && self.prefs.allowOpenAIText { self.refreshKeyStatus() }
                case .failure(let error):
                    self.keyProblem = true
                    if candidate == nil && self.keyPresent { self.refreshKeyStatus() }
                    self.keyResult =
                        error.localizedDescription
                        + (candidate != nil && self.keyPresent ? " Dein bisheriger Schlüssel bleibt erhalten." : "")
                }
                self.refreshMenu()
            }
        }
    }

    func removeKey() {
        guard !prefs.isLocal, !busy, !keyBusy, !transformBusy, !isLocked, !closing, !isolated else { return }
        do {
            keyLookupID = UUID()
            try Core.call("removeKey", ["model": prefs.model])
            keyPresent = false
            clearProbe()
            keyResult = ""
            keyProblem = false
            refreshMenu()
            report("Der lokale Schlüssel wurde entfernt.")
        } catch { showError(error) }
    }
}
