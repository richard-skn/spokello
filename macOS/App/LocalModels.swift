import Foundation

struct LocalModel: Identifiable {
    let id: String
    let name: String
    let bytes: Int
    let installed: Bool
    let sizeOK: Bool
    let verified: Bool
    let file: String

    init(_ row: Fields) {
        id = row.string("id")
        name = row.string("name")
        bytes = row.int("bytes")
        installed = row.flag("installed")
        sizeOK = row.flag("sizeOK")
        verified = row.flag("verified")
        file = row.string("file")
    }

    var size: String { Int64(bytes).formatted(.byteCount(style: .file).locale(AppLanguage.locale)) }
    var featured: Bool {
        ["local/tiny", "local/base", "local/small", "local/medium", "local/turbo", "local/large-v3"].contains(id)
    }
    var family: String {
        file.replacingOccurrences(of: "ggml-", with: "").components(separatedBy: "-q")[0].replacingOccurrences(
            of: ".bin", with: "")
    }
    var displayName: String { name.replacingOccurrences(of: "Whisper ", with: "") }
    var estimatedMemoryMB: Int {
        // Approximate upper planning values from whisper.cpp's unquantized models.
        switch family {
        case "tiny": 273
        case "base": 388
        case "small": 852
        case "medium": 2100
        default: 3900
        }
    }
    func matches(_ query: String) -> Bool {
        let normalized = query.lowercased().replacingOccurrences(of: "openai/", with: "")
            .replacingOccurrences(of: "ggerganov/whisper.cpp", with: "whisper")
            .replacingOccurrences(of: "-", with: " ")
        let terms = normalized.split(separator: " ")
        let text = "\(name) \(id) \(file)".lowercased().replacingOccurrences(of: "-", with: " ")
        return terms.allSatisfy { text.contains($0) }
    }
}

struct LocalCapacity {
    let memory: Int
    let cores: Int
    let disk: Int?
    static func current() -> LocalCapacity {
        let device = ProcessInfo.processInfo
        let home = FileManager.default.homeDirectoryForCurrentUser
        let disk = try? home.resourceValues(forKeys: [.volumeAvailableCapacityKey]).volumeAvailableCapacity
        return LocalCapacity(
            memory: Int(device.physicalMemory / 1_048_576), cores: device.activeProcessorCount, disk: disk)
    }

    func fits(_ item: LocalModel) -> Bool { item.installed || disk.map { $0 >= item.bytes + 100_000_000 } ?? true }
    func advice(_ item: LocalModel) -> String {
        if !fits(item) { return tr("Zu wenig freier Speicher") }
        if item.installed && !item.sizeOK { return tr("Datei unvollständig") }
        if item.estimatedMemoryMB * 3 > memory || (item.estimatedMemoryMB > 2000 && cores < 6) {
            return tr("Kann langsam sein")
        }
        if item.id == "local/small" { return tr("Empfohlen") }
        if item.estimatedMemoryMB > 2000 { return tr("Rechenintensiv") }
        return tr("Gut geeignet")
    }
}

struct LocalModelState {
    var rows: [LocalModel] = []
    var runtime = false
    var checking = Set<String>()
    var capacity = LocalCapacity.current()
    func ready(_ id: String) -> Bool {
        runtime && rows.contains { $0.id == id && $0.verified }
    }
    var operation: String?
    var downloading: String?
    var downloadID = UUID()
    var progress: Double = 0
    var shouldStop = false
    var error = ""

    var downloadStatus: String {
        if shouldStop { return tr("Wird abgebrochen …") }
        if progress >= 1 { return tr("Wird geprüft …") }
        return min(progress, 0.99).formatted(.percent.precision(.fractionLength(0)).locale(AppLanguage.locale))
    }
}

extension AppModel {
    func loadLocalModels() {
        guard !closing else { return }
        #if SPOKELLO_DEV
            if isolated && !local.rows.isEmpty { return }
        #endif
        do {
            let data = try Core.object("localModels")
            local.runtime = data.flag("runtime")
            let rows = data.rows("models")
            local.rows = rows.map(LocalModel.init)
            #if SPOKELLO_DEV
                if isolated { local.runtime = true }
            #endif
            if let id = local.downloading, let row = rows.first(where: { $0.string("id") == id }) {
                let progress = Double(row.int("received")) / Double(max(1, row.int("bytes")))
                // The core clears its byte counter when verification completes.
                local.progress = max(local.progress, min(1, progress))
            }
        } catch {
            local.error = error.spokelloMessage
            local.rows = []
            local.runtime = false
        }
    }

    func checkLocalModel(_ id: String) { checkLocalModels([id]) }

    func checkLocalModels(_ ids: Set<String>) {
        guard !isLocked, !closing else { return }
        loadLocalModels()
        let pending = local.rows.filter {
            ids.contains($0.id) && $0.installed && !$0.verified && !local.checking.contains($0.id)
        }.map(\.id)
        guard !pending.isEmpty else { return }
        local.error = ""
        local.checking.formUnion(pending)
        DispatchQueue.global(qos: .utility).async { [weak self] in
            for id in pending {
                let check = Result { try Core.call("localReady", ["model": id]) }
                DispatchQueue.main.async {
                    guard let self, !self.closing else { return }
                    self.local.checking.remove(id)
                    guard !self.isLocked else { return }
                    self.loadLocalModels()
                    if case .failure(let error) = check { self.local.error = error.spokelloMessage }
                    self.refreshMenu()
                }
            }
        }
    }

    func changeLocalModel(_ item: LocalModel, remove: Bool) {
        guard !isLocked, !closing, !busy, !keyBusy, !transformBusy,
            local.operation == nil, !local.checking.contains(item.id),
            local.rows.contains(where: { $0.id == item.id && $0.installed == remove })
        else { return }
        if notice?.downloadedModel != nil { notice = nil }
        #if SPOKELLO_DEV
            if isolated {
                guard !remove || prefs.assignedUses(item.id).isEmpty else { return }
                if setup || remove {
                    devInstall(item, remove: remove)
                } else {
                    local.error = ""
                    local.operation = item.id
                    startDownload(item)
                }
                return
            }
        #endif
        guard !isolated else { return }
        if remove && !prefs.assignedUses(item.id).isEmpty && local.ready(item.id) {
            report(tr("Weise zuerst unter „Audio & Sprache“ ein anderes Modell zu."), error: true)
            return
        }
        local.capacity = .current()
        guard remove || (local.runtime && local.capacity.fits(item)) else {
            local.error =
                local.runtime ? tr("Für den Download ist zu wenig Platz frei.") : tr("Die lokale Erkennung fehlt.")
            return
        }
        // The user's choice is made when starting the download. A window
        // transition during verification must not turn it into a passive install.
        let activate = !remove && setup && prefs.step == 2
        let initialModel = prefs.batchModel
        let initialLive = prefs.live
        let id = item.id
        local.error = ""
        local.operation = id
        if !remove { startDownload(item) }
        DispatchQueue.global(qos: .utility).async { [weak self] in
            let result = Result { try Core.call(remove ? "removeLocalModel" : "localDownload", ["model": id]) }
            DispatchQueue.main.async {
                guard let self, self.local.operation == id, !self.closing else { return }
                let stopped = self.local.shouldStop
                self.endModelOperation()
                switch result {
                case .success:
                    if !remove && !stopped {
                        self.downloadFinished(
                            item,
                            activate: activate && self.prefs.batchModel == initialModel
                                && self.prefs.live == initialLive)
                    }
                    self.local.capacity = .current()
                case .failure(let error):
                    if !stopped { self.local.error = error.spokelloMessage }
                }
                self.refreshMenu()
            }
        }
    }

    private func startDownload(_ item: LocalModel) {
        local.downloadID = UUID()
        local.downloading = item.id
        local.shouldStop = false
        local.progress = 0
        watchDownload(item)
    }

    private func endModelOperation() {
        local.operation = nil
        local.downloading = nil
        local.shouldStop = false
        local.progress = 0
        loadLocalModels()
    }

    private func downloadFinished(_ item: LocalModel, activate: Bool) {
        guard !closing, !isLocked, local.ready(item.id) else { return }
        if activate { prefs.assignSpeech(item.id, to: .dictation) }
        guard notice?.error != true else { return }
        report(tr("{0} wurde heruntergeladen.", item.name), downloadedModel: item.name)
    }

    private func watchDownload(_ item: LocalModel) {
        let downloadID = local.downloadID
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { [weak self] in
            guard let self, !self.closing, self.local.downloadID == downloadID, self.local.downloading == item.id
            else { return }
            #if SPOKELLO_DEV
                if self.isolated {
                    if self.local.shouldStop || self.isLocked {
                        self.endModelOperation()
                    } else if self.local.progress >= 1 {
                        self.devInstall(item, activate: false)
                        self.endModelOperation()
                        self.downloadFinished(item, activate: false)
                    } else {
                        self.local.progress = min(1, self.local.progress + 0.05)
                        self.watchDownload(item)
                    }
                    return
                }
            #endif
            if self.local.shouldStop { self.stopDownload() } else { self.loadLocalModels() }
            self.watchDownload(item)
        }
    }

    func stopDownload() {
        guard let id = local.downloading else { return }
        local.shouldStop = true
        guard !isolated else { return }
        _ = try? Core.call("cancelDownload", ["model": id])
    }
}
