import Foundation

struct LocalModel: Identifiable {
    let id: String
    let name: String
    let bytes: Int
    let installed: Bool
    let sizeOK: Bool

    init(_ row: Fields) {
        id = row.string("id")
        name = row.string("name")
        bytes = row.int("bytes")
        installed = row.flag("installed")
        sizeOK = row.flag("sizeOK")
    }

    var size: String { ByteCountFormatter.string(fromByteCount: Int64(bytes), countStyle: .file) }
    var detail: String {
        switch id {
        case "local/tiny": "Schnell für kurze Sätze. Weniger genau bei Namen."
        case "local/base": "Klein und sparsam für einfache Diktate."
        case "local/small": "Guter Einstieg für längere deutsche Texte."
        case "local/medium": "Mehr Rechenaufwand für anspruchsvolle Aufnahmen."
        case "local/turbo": "Großes Modell mit beschleunigter Erkennung."
        default: "Mehrsprachig"
        }
    }
}

struct LocalModelState {
    var rows: [LocalModel] = []
    var runtime = false
    var verified: String?
    var checking: String?
    var awaitingActivation: String?
    var operation: String?
    var downloading: String?
    var progress: Double = 0
    var shouldStop = false
    var error = ""
}

extension AppModel {
    func loadLocalModels() {
        guard !closing else { return }
        do {
            let data = try Core.object("localModels")
            local.runtime = data.flag("runtime")
            let rows = data.rows("models")
            local.rows = rows.map(LocalModel.init)
            if let active = local.verified,
                !local.runtime || !rows.contains(where: { $0.string("id") == active && $0.flag("verified") })
            {
                local.verified = nil
            }
            if let id = local.downloading, let row = rows.first(where: { $0.string("id") == id }) {
                local.progress = min(1, Double(row.int("received")) / Double(max(1, row.int("bytes"))))
            }
        } catch {
            local.error = error.localizedDescription
            local.verified = nil
            local.rows = []
            local.runtime = false
        }
    }

    func checkLocalModel(_ id: String) {
        guard !isLocked, !closing, prefs.isLocal, prefs.batchModel == id else { return }
        local.error = ""
        local.checking = nil
        loadLocalModels()
        guard local.rows.contains(where: { $0.id == id && $0.installed }) else {
            local.verified = nil
            return
        }
        local.checking = id
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let check = Result { try Core.call("localReady", ["model": id]) }
            DispatchQueue.main.async {
                guard let self, !self.closing, !self.isLocked, self.prefs.isLocal, self.prefs.batchModel == id,
                    self.local.checking == id
                else { return }
                self.local.checking = nil
                switch check {
                case .success: self.local.verified = id
                case .failure(let error):
                    self.local.verified = nil
                    self.local.error = error.localizedDescription
                }
                self.refreshMenu()
            }
        }
    }

    func changeLocalModel(_ item: LocalModel, remove: Bool) {
        guard !isLocked, !closing, !isolated, !busy, prefs.isLocal, !keyBusy, !transformBusy,
            local.operation == nil, local.rows.contains(where: { $0.id == item.id && $0.installed == remove })
        else { return }
        let id = item.id
        local.error = ""
        local.operation = id
        if local.awaitingActivation == id { local.awaitingActivation = nil }
        if remove {
            if local.checking == id { local.checking = nil }
            if local.verified == id { local.verified = nil }
        } else {
            local.downloading = id
            local.shouldStop = false
            local.progress = 0
            watchDownload(id)
        }
        DispatchQueue.global(qos: .utility).async { [weak self] in
            let result = Result { try Core.call(remove ? "removeLocalModel" : "localDownload", ["model": id]) }
            DispatchQueue.main.async {
                guard let self, self.local.operation == id, !self.closing else { return }
                let stopped = self.local.shouldStop
                self.local.operation = nil
                self.local.downloading = nil
                self.local.shouldStop = false
                self.loadLocalModels()
                switch result {
                case .success:
                    if !remove { self.downloadFinished(id, stopped: stopped) }
                case .failure(let error):
                    if !stopped { self.local.error = error.localizedDescription }
                }
                self.refreshMenu()
            }
        }
    }

    func downloadFinished(_ id: String, stopped: Bool) {
        guard !closing, prefs.isLocal else { return }
        if prefs.batchModel == id {
            // A late Stop can race the atomic installation. Reflect the actual file.
            if !isLocked { checkLocalModel(id) }
        } else if !stopped {
            // Never switch the source of an active recording or change it behind a lock screen.
            if busy || isLocked || transformBusy || keyBusy {
                local.awaitingActivation = id
            } else {
                prefs.selectModel(id)
            }
        }
    }

    private func watchDownload(_ id: String) {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { [weak self] in
            guard let self, !self.closing, self.local.downloading == id else { return }
            if self.local.shouldStop { self.stopDownload() } else { self.loadLocalModels() }
            self.watchDownload(id)
        }
    }

    func stopDownload() {
        guard let id = local.downloading else { return }
        local.shouldStop = true
        _ = try? Core.call("cancelDownload", ["model": id])
    }
}
