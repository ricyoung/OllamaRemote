import Foundation

/// Removes `<think>…</think>` reasoning from streamed text, including tags that
/// arrive split across chunks.
struct ThinkTagFilter {
    private static let openTag = "<think>"
    private static let closeTag = "</think>"

    private var buffer = ""
    private var insideThink = false
    /// Text removed from inside `<think>` blocks since the last `takeReasoning()`.
    private var capturedReasoning = ""
    /// Set after `</think>`: drop the blank lines models put before the answer,
    /// which may arrive in later chunks.
    private var trimLeadingNewlines = false

    /// Feeds one streamed chunk and returns the text that is safe to show now.
    mutating func consume(_ chunk: String) -> String {
        buffer += chunk
        var output = ""

        while true {
            let tag = insideThink ? Self.closeTag : Self.openTag
            if let range = buffer.range(of: tag) {
                if insideThink {
                    capturedReasoning += buffer[..<range.lowerBound]
                } else {
                    output += emit(buffer[..<range.lowerBound])
                }
                buffer.removeSubrange(..<range.upperBound)
                insideThink.toggle()
                if !insideThink {
                    trimLeadingNewlines = true
                }
                continue
            }

            // Hold back a possible partial tag at the end of the buffer.
            let keep = Self.partialTagSuffixLength(buffer, tag: tag)
            let cut = buffer.index(buffer.endIndex, offsetBy: -keep)
            if insideThink {
                capturedReasoning += buffer[..<cut]
            } else {
                output += emit(buffer[..<cut])
            }
            buffer = String(buffer[cut...])
            return output
        }
    }

    /// Returns whatever is still held back once the stream has ended.
    mutating func finish() -> String {
        defer { buffer = "" }
        if insideThink {
            capturedReasoning += buffer
            return ""
        }
        return emit(Substring(buffer))
    }

    /// Returns the reasoning removed since the last call, and clears it.
    mutating func takeReasoning() -> String {
        defer { capturedReasoning = "" }
        return capturedReasoning
    }

    /// Removes `<think>` blocks from a complete (non-streamed) reply.
    static func strip(_ text: String) -> String {
        var filter = ThinkTagFilter()
        return filter.consume(text) + filter.finish()
    }

    private mutating func emit(_ text: Substring) -> String {
        guard trimLeadingNewlines else { return String(text) }
        let trimmed = text.drop(while: \.isNewline)
        if !trimmed.isEmpty {
            trimLeadingNewlines = false
        }
        return String(trimmed)
    }

    private static func partialTagSuffixLength(_ text: String, tag: String) -> Int {
        let maxLength = min(text.count, tag.count - 1)
        guard maxLength > 0 else { return 0 }
        for length in stride(from: maxLength, through: 1, by: -1)
        where tag.hasPrefix(text.suffix(length)) {
            return length
        }
        return 0
    }
}
