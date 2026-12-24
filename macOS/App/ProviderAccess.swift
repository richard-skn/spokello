import Foundation

extension AppModel {
    /// Only ask the keychain about configured services on startup. Browsing the catalog
    /// loads the other badges once, without contacting any API.
    func refreshKeyStatus(catalog: Bool = false) {
        guard !keyBusy, !isolated, !closing, !isLocked else { return }
        let lookup = UUID()
        keyLookupID = lookup
        let routes = SpeechUse.allCases.map { prefs.forUse($0) }
        let localIDs = Set(routes.filter(\.isLocal).map(\.batchModel))
        if !localIDs.isEmpty { checkLocalModels(localIDs) }
        let services = Set(
            routes.map(\.provider)
                + SpeechUse.allCases.compactMap { use in
                    let text = prefs.textChoice(for: use)
                    return text.isEmpty ? nil : SpeechCatalog.provider(text)
                })
        let checks = SpeechCatalog.credentials.filter { provider, _ in
            catalog || services.contains(provider)
        }
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let results = checks.map { provider, id in
                (provider, Result { try Core.call("hasKey", ["model": id]) as? Bool == true })
            }
            DispatchQueue.main.async {
                guard let self, self.keyLookupID == lookup, !self.keyBusy, !self.closing, !self.isLocked else {
                    return
                }
                var connected = self.storedProviders
                for (provider, result) in results {
                    if (try? result.get()) == true { connected.insert(provider) } else { connected.remove(provider) }
                    if case .failure(let error) = result, services.contains(provider) { self.showError(error) }
                }
                self.updateConnections(connected)
            }
        }
    }

    private func updateConnections(_ providers: Set<String>) {
        storedProviders = providers
        refreshMenu()
    }

    func checkKey(_ candidate: String? = nil, for model: String) {
        guard !keyBusy, !busy, !transformBusy, !isLocked, !closing, !isolated else { return }
        let provider = SpeechCatalog.provider(model)
        guard SpeechCatalog.credentials[provider] != nil else { return }
        keyLookupID = UUID()
        keyProvider = provider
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
                guard !self.closing, !self.isLocked else { return }
                switch result {
                case .success:
                    if self.expiredProvider == provider { self.expiredProvider = nil }
                    self.updateConnections(self.storedProviders.union([provider]))
                    if candidate != nil { self.clearProbe() }
                    self.keyProblem = false
                    let checked =
                        SpeechCatalog.verifiesModel(provider)
                        ? SpeechCatalog.title(model) : SpeechCatalog.name(provider)
                    let success =
                        provider == "elevenlabs" ? tr("Modellliste abgerufen") : tr("{0} erreichbar", checked)
                    self.keyResult = "\(success) · \(ms) ms"
                case .failure(let error):
                    self.keyProblem = true
                    let code = self.recordFailure(error, fallback: "SP-KEY-01")
                    if candidate == nil && code == "SP-KEY-03" { self.expiredProvider = provider }
                    self.keyResult =
                        error.spokelloMessage
                        + (candidate != nil && self.connected(provider)
                            ? tr(" Dein bisheriger Schlüssel bleibt erhalten.") : "")
                }
                self.refreshKeyStatus(catalog: self.selected == .account)
            }
        }
    }

    func removeKey(for id: String) {
        let provider = SpeechCatalog.provider(id)
        guard SpeechCatalog.credentials[provider] != nil, !busy, !keyBusy, !transformBusy, !isLocked, !closing,
            !isolated
        else { return }
        do {
            keyLookupID = UUID()
            try Core.call("removeKey", ["model": id])
            updateConnections(storedProviders.subtracting([provider]))
            if SpeechCatalog.provider(prefs.textChoice(for: .meeting)) == provider {
                prefs.automaticMeetingAnalysis = false
            }
            clearProbe()
            keyResult = ""
            keyProblem = false
            report(tr("Der Schlüssel für {0} wurde von diesem Mac entfernt.", SpeechCatalog.name(provider)))
        } catch { showError(error, issue: recordFailure(error, fallback: "SP-KEY-01") != nil) }
    }
}
