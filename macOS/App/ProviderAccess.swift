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
        let checks = SpeechCatalog.providers.compactMap { provider -> (String, String)? in
            guard catalog || services.contains(provider),
                let id = SpeechCatalog.models.first(where: { SpeechCatalog.provider($0) == provider })
            else { return nil }
            return (provider, id)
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
        guard SpeechCatalog.providers.contains(provider) else { return }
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
                    self.updateConnections(self.storedProviders.union([provider]))
                    if candidate != nil { self.clearProbe() }
                    self.keyProblem = false
                    let checked =
                        SpeechCatalog.verifiesModel(provider)
                        ? SpeechCatalog.title(model) : SpeechCatalog.name(provider)
                    let success = provider == "elevenlabs" ? "Modellliste abgerufen" : "\(checked) erreichbar"
                    self.keyResult = "\(success) · \(ms) ms"
                case .failure(let error):
                    self.keyProblem = true
                    self.keyResult =
                        error.localizedDescription
                        + (candidate != nil && self.connected(provider)
                            ? " Dein bisheriger Schlüssel bleibt erhalten." : "")
                }
                self.refreshKeyStatus(catalog: self.selected == .account)
            }
        }
    }

    func removeKey(for id: String) {
        let provider = SpeechCatalog.provider(id)
        guard SpeechCatalog.providers.contains(provider), !busy, !keyBusy, !transformBusy, !isLocked, !closing,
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
            report("Der Schlüssel für \(SpeechCatalog.name(provider)) wurde von diesem Mac entfernt.")
        } catch { showError(error) }
    }
}
