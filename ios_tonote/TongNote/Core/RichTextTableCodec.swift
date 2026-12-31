import Foundation

enum RichTextTableCodec {
    static let cellColors: [String?] = [
        nil, "#F2F2F4", "#D8D9DE", "#B9BCC5", "#8E929B",
        "#FBE4D6", "#FCEFB4", "#DCEFD8", "#D6EFF0", "#D9E6F8",
        "#5B5B60", "#8B8F98", "#7A5AF8", "#C86DD7", "#E5484D",
        "#F59E42", "#F7CE46", "#35A45A", "#2EB3AB", "#2F7BEE"
    ]

    static func makeTableHTML(rows: Int, columns: Int, fullWidth: Bool = false) -> String {
        var html = "<table"
        if !fullWidth {
            html += " data-fullwidth=\"0\""
        }
        html += ">"
        for _ in 0..<min(max(rows, 1), 100) {
            html += "<tr>"
            for _ in 0..<min(max(columns, 1), 32) {
                html += "<td><p></p></td>"
            }
            html += "</tr>"
        }
        html += "</table>"
        return html
    }

    static let tableCSS = """
    table{border-collapse:collapse;width:100%;margin:8px 0;}
    table[data-fullwidth="0"]{width:auto;}
    td,th{border:1px solid #d9dadf;padding:6px 10px;min-width:60px;vertical-align:top;}
    td[data-align="center"]{text-align:center;}
    td[data-align="right"]{text-align:right;}
    td[data-align="justify"]{text-align:justify;}
    """
}
