import Foundation

enum RichTextHTMLCodec {
    static func escapeText(_ text: String) -> String {
        text
            .replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
    }

    static func escapeAttribute(_ text: String) -> String {
        escapeText(text)
            .replacingOccurrences(of: "\"", with: "&quot;")
            .replacingOccurrences(of: "'", with: "&#39;")
    }

    static func unescapeEntities(_ text: String) -> String {
        var result = text
        let entities: [(String, String)] = [
            ("&amp;", "&"),
            ("&lt;", "<"),
            ("&gt;", ">"),
            ("&quot;", "\""),
            ("&#39;", "'"),
            ("&apos;", "'"),
            ("&nbsp;", " ")
        ]
        for (entity, value) in entities {
            result = result.replacingOccurrences(of: entity, with: value)
        }
        return result
    }

    static func visibleText(_ html: String) -> String {
        var result = ""
        var inTag = false
        for character in html {
            switch character {
            case "<":
                inTag = true
            case ">":
                inTag = false
            default:
                if !inTag { result.append(character) }
            }
        }
        return unescapeEntities(result).replacingOccurrences(of: "\u{00A0}", with: " ")
    }

    static func textLength(_ html: String) -> Int {
        visibleText(html).filter { !$0.isWhitespace }.count
    }

    static func plainText(_ html: String) -> String {
        var text = html
        text = RegexTool.replace("<br\\s*/?>", in: text, options: [.caseInsensitive]) { _, _ in "\n" }
        text = RegexTool.replace(
            "</(p|div|li|h[1-6]|blockquote|pre|tr)>",
            in: text,
            options: [.caseInsensitive]
        ) { _, _ in "\n" }
        text = RegexTool.replace("<[^>]+>", in: text) { _, _ in "" }
        let unescaped = unescapeEntities(text).replacingOccurrences(of: "\u{00A0}", with: " ")
        return unescaped
            .components(separatedBy: "\n")
            .map { line in
                RegexTool.replace("\\s+$", in: line) { _, _ in "" }
            }
            .joined(separator: "\n")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
