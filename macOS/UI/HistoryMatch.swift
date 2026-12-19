import Foundation

enum HistoryMatch {
    /// Highlights all terms. Collapsed rows prefer matches missing from the other displayed fields.
    static func preview(
        _ text: String, query: String, expanded: Bool, matchedElsewhere: [String] = []
    ) -> AttributedString {
        guard !text.isEmpty, query.utf8.count <= 512 else { return AttributedString(text) }
        let terms = Set(query.split(whereSeparator: \.isWhitespace).map { $0.lowercased() })
        guard !terms.isEmpty else { return AttributedString(text) }
        let patterns = terms.sorted { $0.count > $1.count }.map(spellings)
        guard
            let search = try? NSRegularExpression(pattern: patterns.joined(separator: "|"), options: .caseInsensitive)
        else {
            return AttributedString(text)
        }

        let source = text.precomposedStringWithCanonicalMapping
        let excerpt =
            expanded ? source[...] : snippet(source, search: search, patterns: patterns, other: matchedElsewhere)
        let visible = String(excerpt)
        let ns = visible as NSString
        var result = AttributedString(visible)
        search.enumerateMatches(in: visible, range: NSRange(location: 0, length: ns.length)) { match, _, _ in
            guard let match,
                let range = Range<AttributedString.Index>(
                    ns.rangeOfComposedCharacterSequences(for: match.range), in: result)
            else { return }
            result[range].inlinePresentationIntent = .stronglyEmphasized
        }
        if excerpt.startIndex != source.startIndex { result = AttributedString("… ") + result }
        if excerpt.endIndex != source.endIndex { result += AttributedString(" …") }
        return result
    }

    private static func snippet(
        _ source: String, search: NSRegularExpression, patterns: [String], other: [String]
    ) -> Substring {
        let range = NSRange(source.startIndex..., in: source)
        var preferred: NSTextCheckingResult?
        if patterns.count > 1, other.contains(where: { !$0.isEmpty }) {
            let fields = other.map(\.precomposedStringWithCanonicalMapping)
            let missing = patterns.filter { pattern in
                !fields.contains { $0.range(of: pattern, options: [.regularExpression, .caseInsensitive]) != nil }
            }
            if !missing.isEmpty, missing.count < patterns.count {
                preferred = try? NSRegularExpression(
                    pattern: missing.joined(separator: "|"), options: .caseInsensitive
                )
                .firstMatch(in: source, range: range)
            }
        }
        guard let first = preferred ?? search.firstMatch(in: source, range: range),
            let match = Range((source as NSString).rangeOfComposedCharacterSequences(for: first.range), in: source)
        else { return source.prefix(280) }
        let leading = source[..<match.lowerBound].suffix(112)
        var start = source.startIndex
        if leading.startIndex != start || leading.filter(\.isNewline).count >= 3 {
            let context = leading.suffix(48)
            let boundary = context.lastIndex(where: \.isNewline) ?? context.firstIndex(where: \.isWhitespace)
            start = boundary.map { source.index(after: $0) } ?? context.startIndex
        }
        let end = max(source[start...].prefix(280).endIndex, match.upperBound)
        return source[start..<end]
    }

    // Mirror the two German spellings used in the library. ICU case folding also matches ß with ss.
    private static func spellings(_ term: String) -> String {
        var plain = NSRegularExpression.escapedPattern(for: term.precomposedStringWithCanonicalMapping)
        // A substring may start or end inside a German digraph, e.g. "stras" in "Straße".
        if plain.hasPrefix("s") && !plain.hasPrefix("ss") { plain = "[sß]" + plain.dropFirst() }
        if plain.hasSuffix("s") && !plain.hasSuffix("ss") { plain = plain.dropLast() + "[sß]" }
        var expanded = plain
        for (umlaut, base) in [("ä", "a"), ("ö", "o"), ("ü", "u")] {
            plain = plain.replacingOccurrences(of: umlaut, with: base)
                .replacingOccurrences(of: base, with: "[\(base)\(umlaut)]")
            expanded = expanded.replacingOccurrences(of: umlaut, with: base + "e")
                .replacingOccurrences(of: base + "e", with: "(?:\(base)e|\(umlaut))")
        }
        if expanded.hasPrefix("e") { expanded = "[eäöü]" + expanded.dropFirst() }
        return plain == expanded ? plain : "\(expanded)|\(plain)"
    }
}
