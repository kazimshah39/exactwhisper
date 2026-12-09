import Foundation

/// One tokenization and key policy for validation, conflict detection and matching.
/// Keys fold case in a fixed locale but keep accents and punctuation. Whitespace within a line
/// is flexible; phrase corrections cannot match across a line break unless it is in the trigger.
struct DictionaryPhrase: Hashable {
    enum Token: Hashable {
        case word(String), symbol(Character), space, lineBreak
    }

    struct Rule {
        let phrase: DictionaryPhrase
        let replacement: String
        let personal: Bool
    }

    private struct Span {
        let token: Token
        let range: Range<String.Index>
    }

    private struct Node {
        var edges: [Token: Int] = [:]
        var rule: Rule?
    }

    let tokens: [Token]

    init(_ text: String) { tokens = Self.spans(in: text).map(\.token) }

    /// Find personal ranges first and allow pack rules to match only the remaining parts of the
    /// original transcript. Within a tier use leftmost, then longest. Emit all replacements once.
    static func replace(in text: String, rules: [Rule]) -> String {
        guard !text.isEmpty, !rules.isEmpty else { return text }
        var trie = [Node()]
        for rule in rules {
            var current = 0
            for token in rule.phrase.tokens {
                if let edge = trie[current].edges[token] {
                    current = edge
                } else {
                    let edge = trie.count
                    trie.append(Node())
                    trie[current].edges[token] = edge
                    current = edge
                }
            }
            trie[current].rule = rule
        }

        let spans = spans(in: text)
        typealias Match = (start: Int, end: Int, replacement: String)
        func longest(at start: Int, before limit: Int, personal: Bool) -> Match? {
            var best: Match?
            var node = 0
            var end = start
            while end < limit, let edge = trie[node].edges[spans[end].token] {
                node = edge
                if let rule = trie[node].rule, rule.personal == personal {
                    best = (start, end, rule.replacement)
                }
                end += 1
            }
            return best
        }

        var personalMatches: [Match] = []
        if rules.contains(where: \.personal) {
            var start = 0
            while start < spans.count {
                if let match = longest(at: start, before: spans.count, personal: true) {
                    personalMatches.append(match)
                    start = match.end + 1
                } else {
                    start += 1
                }
            }
        }

        var result = String()
        var cursor = text.startIndex
        func emit(_ match: Match) {
            result += text[cursor..<spans[match.start].range.lowerBound]
            result += match.replacement
            cursor = spans[match.end].range.upperBound
        }

        var start = 0
        var personalIndex = 0
        while start < spans.count {
            let nextPersonal = personalIndex < personalMatches.count ? personalMatches[personalIndex] : nil
            if let nextPersonal, start == nextPersonal.start {
                emit(nextPersonal)
                start = nextPersonal.end + 1
                personalIndex += 1
            } else if let pack = longest(at: start, before: nextPersonal?.start ?? spans.count, personal: false) {
                emit(pack)
                start = pack.end + 1
            } else {
                start += 1
            }
        }
        guard cursor != text.startIndex else { return text }
        result += text[cursor...]
        return result
    }

    private static func spans(in text: String) -> [Span] {
        var spans: [Span] = []
        var start = text.startIndex
        while start < text.endIndex {
            let character = text[start]
            var end = text.index(after: start)
            let token: Token
            if isWord(character) {
                while end < text.endIndex, isWord(text[end]) { text.formIndex(after: &end) }
                let key = text[start..<end].folding(options: .caseInsensitive, locale: Locale(identifier: "en_US_POSIX"))
                token = .word(key)
            } else if character.isNewline {
                token = .lineBreak
            } else if character.isWhitespace {
                while end < text.endIndex, text[end].isWhitespace, !text[end].isNewline { text.formIndex(after: &end) }
                token = .space
            } else {
                token = .symbol(character)
            }
            spans.append(Span(token: token, range: start..<end))
            start = end
        }
        return spans
    }

    private static func isWord(_ character: Character) -> Bool {
        character.isLetter || character.isNumber || character == "_"
    }
}

/// Clean changes whitespace, not words or punctuation. Keep line breaks, skip any smart
/// quote/case rewriting, and preserve French spacing before double punctuation.
func cleanDictationSpacing(_ text: String, language: String?) -> String {
    let french = language?.split(whereSeparator: { $0 == "-" || $0 == "_" }).first?.lowercased() == "fr"
    let closePunctuation: Set<Character> = french ? [",", ".", ")", "]", "}"] : [",", ".", "!", "?", ";", ":", ")", "]", "}"]
    let openPunctuation: Set<Character> = ["(", "[", "{"]
    var result = String()
    var previous: Character?
    var spacing: Character?
    var lineBreaks = String()
    for character in text {
        if character.isNewline {
            if previous != nil { lineBreaks.append(character) }
            spacing = nil
        } else if character.isWhitespace {
            // Preserve nonbreaking spaces (e.g. French typography and grouped numbers).
            if spacing == nil || character == "\u{00A0}" || character == "\u{202F}" {
                spacing = character == "\u{00A0}" || character == "\u{202F}" ? character : " "
            }
        } else {
            if !lineBreaks.isEmpty {
                result += lineBreaks
                lineBreaks.removeAll(keepingCapacity: true)
            } else if let previous, let spacing,
                      !closePunctuation.contains(character), !openPunctuation.contains(previous) {
                result.append(spacing)
            }
            result.append(character)
            spacing = nil
            previous = character
        }
    }
    return result
}
