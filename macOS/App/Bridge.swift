import Foundation

typealias Fields = [String: Any]

struct AppError: LocalizedError {
    let message: String
    init(_ message: String) { self.message = message }
    var errorDescription: String? { message }
}

extension Dictionary where Key == String, Value == Any {
    func string(_ key: String, _ other: String = "") -> String { self[key] as? String ?? other }
    func int(_ key: String, _ other: Int = 0) -> Int { self[key] as? Int ?? other }
    func flag(_ key: String) -> Bool { self[key] as? Bool ?? false }
    func fields(_ key: String) -> Fields { self[key] as? Fields ?? [:] }
    func rows(_ key: String) -> [Fields] { self[key] as? [Fields] ?? [] }
}

struct LocalItem: Identifiable {
    let value: Fields
    init(_ value: Fields) { self.value = value }
    var id: String { value.string("id", value.string("term")) }
    var text: String { value.string("text") }
    var title: String { value.string("title") }
    var time: Date { Date(timeIntervalSince1970: Double(value.int("updatedAt", value.int("createdAt")))) }
    var projectID: String? { value["projectId"] as? String }
    var name: String { value.string("name") }
}

/// No local HTTP server, web view or file-based IPC. The native shell calls the Rust library in process.
enum Core {
    private static func decode(_ pointer: UnsafeMutablePointer<CChar>?) throws -> Any {
        guard let pointer else { throw AppError("Der Rust-Kern antwortet nicht.") }
        defer { wl_free(pointer) }
        let data = Data(bytesNoCopy: pointer, count: strlen(pointer), deallocator: .none)
        guard let result = try JSONSerialization.jsonObject(with: data) as? Fields else {
            throw AppError("Whisperless hat ungültige Daten zurückgegeben.")
        }
        if let message = result["error"] as? String { throw AppError(message) }
        return result["value"] ?? NSNull()
    }

    @discardableResult
    static func call(_ operation: String, _ values: Fields = [:]) throws -> Any {
        guard JSONSerialization.isValidJSONObject(values) else { throw AppError("Ungültige Eingabe.") }
        let json = String(decoding: try JSONSerialization.data(withJSONObject: values), as: UTF8.self)
        return try decode(wl_call(operation, json))
    }

    static func object(_ operation: String, _ values: Fields = [:]) throws -> Fields {
        guard let fields = try call(operation, values) as? Fields else {
            throw AppError("Die Antwort war unvollständig.")
        }
        return fields
    }

    static func list(_ operation: String, _ values: Fields = [:]) throws -> [LocalItem] {
        guard let rows = try call(operation, values) as? [Fields] else {
            throw AppError("Die Liste war unvollständig.")
        }
        return rows.map(LocalItem.init)
    }

    static func validateAndSave(_ token: String, model: String) throws {
        guard !token.utf8.contains(0), !model.utf8.contains(0) else {
            throw AppError("Ungültige Zeichen im Schlüssel.")
        }
        _ = try decode(wl_validate_key(token, model))
    }

    static func append(_ bytes: Data, to id: String) -> Int32 {
        bytes.withUnsafeBytes { buffer in
            guard let start = buffer.bindMemory(to: UInt8.self).baseAddress else { return 0 }
            return wl_append(id, start, bytes.count)
        }
    }

    static func audio(_ id: String) throws -> Data {
        var count = 0
        guard let samples = wl_samples(id, &count), count > 0 else { throw AppError("Keine Aufnahme vorhanden.") }
        defer { wl_free_samples(samples, count) }
        // WAV in memory for AVAudioPlayer. No file in Downloads or temporary directories.
        let byteCount = UInt32(count * 2)
        var wav = Data()
        func tag(_ text: String) { wav.append(contentsOf: text.utf8) }
        func number<T: FixedWidthInteger>(_ n: T) {
            var v = n.littleEndian
            withUnsafeBytes(of: &v) { wav.append(contentsOf: $0) }
        }
        tag("RIFF")
        number(36 + byteCount)
        tag("WAVEfmt ")
        number(UInt32(16))
        number(UInt16(1))
        number(UInt16(1))
        number(UInt32(24_000))
        number(UInt32(48_000))
        number(UInt16(2))
        number(UInt16(16))
        tag("data")
        number(byteCount)
        wav.append(Data(bytes: samples, count: count * 2))
        return wav
    }
}
