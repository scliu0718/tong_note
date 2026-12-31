import Foundation

enum RegexTool {
    static func matches(
        _ pattern: String,
        in string: String,
        options: NSRegularExpression.Options = []
    ) -> [(range: NSRange, groups: [String])] {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: options) else {
            return []
        }
        let ns = string as NSString
        return regex.matches(in: string, range: NSRange(location: 0, length: ns.length)).map { match in
            var groups: [String] = []
            for index in 0..<match.numberOfRanges {
                let range = match.range(at: index)
                groups.append(range.location == NSNotFound ? "" : ns.substring(with: range))
            }
            return (match.range, groups)
        }
    }

    static func replace(
        _ pattern: String,
        in string: String,
        options: NSRegularExpression.Options = [],
        transform: (_ whole: String, _ groups: [String]) -> String
    ) -> String {
        let found = matches(pattern, in: string, options: options)
        if found.isEmpty { return string }
        let ns = string as NSString
        var output = ""
        var cursor = 0
        for item in found {
            if item.range.location > cursor {
                output += ns.substring(
                    with: NSRange(location: cursor, length: item.range.location - cursor)
                )
            }
            output += transform(item.groups.first ?? "", Array(item.groups.dropFirst()))
            cursor = item.range.location + item.range.length
        }
        if cursor < ns.length {
            output += ns.substring(with: NSRange(location: cursor, length: ns.length - cursor))
        }
        return output
    }
}
