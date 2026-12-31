import Foundation

enum ImagePathScanner {
    private static let imageExtensions: Set<String> = [
        "png", "jpg", "jpeg", "gif", "webp", "heic", "heif", "tiff", "tif", "bmp"
    ]

    private static let attachmentPattern =
        "attachments/[0-9A-Fa-f-]{36}/[0-9A-Fa-f-]{36}\\.[A-Za-z0-9]+"

    struct Segment: Equatable {
        let isImage: Bool
        let text: String
    }

    static func attachmentPaths(_ text: String) -> [String] {
        var seen: Set<String> = []
        var result: [String] = []
        for item in RegexTool.matches(attachmentPattern, in: text) {
            guard let value = item.groups.first, !seen.contains(value) else { continue }
            seen.insert(value)
            result.append(value)
        }
        return result
    }

    static func segments(_ text: String) -> [Segment] {
        let pattern =
            "(?:file://)?/[^\\s\"'<>()\\[\\]]+\\.(?:png|jpe?g|gif|webp|heic|heif|tiff?|bmp)(?=[\\s\"',，。；;!?！？]|$)"
        let matches = RegexTool.matches(pattern, in: text, options: [.caseInsensitive])
        let ns = text as NSString
        var result: [Segment] = []
        var cursor = 0
        for item in matches {
            if item.range.location > cursor {
                result.append(
                    Segment(
                        isImage: false,
                        text: ns.substring(
                            with: NSRange(location: cursor, length: item.range.location - cursor)
                        )
                    )
                )
            }
            result.append(Segment(isImage: true, text: item.groups.first ?? ""))
            cursor = item.range.location + item.range.length
        }
        if cursor < ns.length {
            result.append(
                Segment(
                    isImage: false,
                    text: ns.substring(with: NSRange(location: cursor, length: ns.length - cursor))
                )
            )
        }
        return result
    }

    static func containsImagePath(_ text: String) -> Bool {
        segments(text).contains(where: { $0.isImage })
    }

    static func extensionOf(_ path: String) -> String? {
        let name = URL(fileURLWithPath: path).lastPathComponent
        guard let dot = name.lastIndex(of: ".") else { return nil }
        let ext = name[name.index(after: dot)...].lowercased()
        return imageExtensions.contains(ext) ? ext : nil
    }
}
