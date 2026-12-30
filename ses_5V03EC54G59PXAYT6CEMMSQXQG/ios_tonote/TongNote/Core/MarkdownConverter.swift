import Foundation

enum MarkdownConverter {
    static func toHTML(_ markdown: String) -> String {
        var output = ""
        var inList = false
        var listIsOrdered = false
        var paragraph = ""

        func flushParagraph() {
            let text = paragraph.trimmingCharacters(in: .whitespacesAndNewlines)
            if !text.isEmpty {
                output += "<p>\(inline(text))</p>"
            }
            paragraph = ""
        }

        func closeList() {
            if inList {
                output += listIsOrdered ? "</ol>" : "</ul>"
                inList = false
            }
        }

        for rawLine in markdown.components(separatedBy: "\n") {
            let line = rawLine.replacingOccurrences(
                of: "\\s+$",
                with: "",
                options: .regularExpression
            )
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.isEmpty {
                closeList()
                flushParagraph()
            } else if trimmed.hasPrefix("```") {
                closeList()
                flushParagraph()
            } else if trimmed.hasPrefix("### ") {
                closeList()
                flushParagraph()
                output += "<h3>\(inline(String(trimmed.dropFirst(4))))</h3>"
            } else if trimmed.hasPrefix("## ") {
                closeList()
                flushParagraph()
                output += "<h2>\(inline(String(trimmed.dropFirst(3))))</h2>"
            } else if trimmed.hasPrefix("# ") {
                closeList()
                flushParagraph()
                output += "<h1>\(inline(String(trimmed.dropFirst(2))))</h1>"
            } else if trimmed.hasPrefix("> ") {
                closeList()
                flushParagraph()
                output += "<blockquote>\(inline(String(trimmed.dropFirst(2))))</blockquote>"
            } else if trimmed.hasPrefix("- ") || trimmed.hasPrefix("* ") {
                flushParagraph()
                if !inList || listIsOrdered {
                    closeList()
                    output += "<ul>"
                    inList = true
                    listIsOrdered = false
                }
                let item = String(trimmed.dropFirst(2))
                output += "<li>\(inline(item))</li>"
            } else if isOrderedListItem(trimmed) {
                flushParagraph()
                if !inList || !listIsOrdered {
                    closeList()
                    output += "<ol>"
                    inList = true
                    listIsOrdered = true
                }
                let item = trimmed.replacingOccurrences(
                    of: "^\\d+\\.\\s+",
                    with: "",
                    options: .regularExpression
                )
                output += "<li>\(inline(item))</li>"
            } else {
                closeList()
                if !paragraph.isEmpty { paragraph += " " }
                paragraph += trimmed
            }
        }
        closeList()
        flushParagraph()
        return output
    }

    private static func isOrderedListItem(_ line: String) -> Bool {
        line.range(of: "^\\d+\\.\\s+.*", options: .regularExpression) != nil
    }

    private static func inline(_ source: String) -> String {
        var result = RichTextHTMLCodec.escapeText(source)
        result = RegexTool.replace("!\\[([^\\]]*)]\\((attachments/[^)]+)\\)", in: result) { _, groups in
            let alt = groups.count > 0 ? groups[0] : ""
            let src = groups.count > 1 ? groups[1] : ""
            return "<img src=\"\(RichTextHTMLCodec.escapeAttribute(src))\" alt=\"\(RichTextHTMLCodec.escapeAttribute(alt))\">"
        }
        result = RegexTool.replace("\\[([^\\]]+)]\\(([^)]+)\\)", in: result) { _, groups in
            let title = groups.count > 0 ? groups[0] : ""
            let href = groups.count > 1 ? groups[1] : ""
            return "<a href=\"\(RichTextHTMLCodec.escapeAttribute(href))\">\(title)</a>"
        }
        result = RegexTool.replace("`([^`]+)`", in: result) { _, groups in
            "<code>\(groups.first ?? "")</code>"
        }
        result = RegexTool.replace("\\*\\*([^*]+)\\*\\*", in: result) { _, groups in
            "<strong>\(groups.first ?? "")</strong>"
        }
        result = RegexTool.replace("\\*([^*]+)\\*", in: result) { _, groups in
            "<em>\(groups.first ?? "")</em>"
        }
        return result
    }
}
