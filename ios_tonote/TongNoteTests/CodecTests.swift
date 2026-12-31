import XCTest
@testable import TongNote

final class CodecTests: XCTestCase {
    func testRichTextEntitiesAndVisibleText() {
        let html = "<p>A &amp; B &lt; C</p><p>第二段&nbsp;结束</p>"
        XCTAssertEqual(RichTextHTMLCodec.visibleText(html), "A & B < C第二段 结束")
        XCTAssertEqual(RichTextHTMLCodec.textLength("<p>你 好\n世界</p>"), 4)
        XCTAssertEqual(
            RichTextHTMLCodec.plainText("<p>第一行</p><p>第二行<br>第三行</p>"),
            "第一行\n第二行\n第三行"
        )
    }

    func testTableHTMLMatchesControlledFormat() {
        let html = RichTextTableCodec.makeTableHTML(rows: 2, columns: 2)
        XCTAssertTrue(html.hasPrefix("<table data-fullwidth=\"0\">"))
        XCTAssertEqual(html.components(separatedBy: "<tr>").count - 1, 2)
        XCTAssertEqual(html.components(separatedBy: "<td><p></p></td>").count - 1, 4)
        XCTAssertFalse(RichTextTableCodec.makeTableHTML(rows: 1, columns: 1, fullWidth: true).contains("data-fullwidth"))
    }

    func testMarkdownConverter() {
        let markdown = """
        # 标题

        - 第一项
        - **第二项**

        > 引用

        ![图](attachments/11111111-1111-1111-1111-111111111111/22222222-2222-2222-2222-222222222222.png)
        """
        let html = MarkdownConverter.toHTML(markdown)
        XCTAssertTrue(html.contains("<h1>标题</h1>"))
        XCTAssertTrue(html.contains("<ul><li>第一项</li><li><strong>第二项</strong></li></ul>"))
        XCTAssertTrue(html.contains("<blockquote>引用</blockquote>"))
        XCTAssertTrue(html.contains("<img src=\"attachments/11111111-1111-1111-1111-111111111111/22222222-2222-2222-2222-222222222222.png\""))
    }

    func testImagePathScanner() {
        let path = "attachments/11111111-1111-1111-1111-111111111111/22222222-2222-2222-2222-222222222222.png"
        let text = "看图 \(path)，然后继续"
        XCTAssertEqual(ImagePathScanner.attachmentPaths(text), [path])
        XCTAssertEqual(ImagePathScanner.extensionOf(path), "png")
        XCTAssertEqual(ImagePathScanner.segments(text).first?.isImage ?? true, false)
        XCTAssertEqual(ImagePathScanner.segments(text).last?.isImage ?? true, false)
        XCTAssertTrue(ImagePathScanner.containsImagePath(text))
    }

    func testNoteJSONCompatibilityDefaults() throws {
        let minimal = """
        {"id":"A","title":"旧数据","body":"正文","createdAt":"2026-01-01T00:00:00Z","updatedAt":"2026-01-02T00:00:00Z"}
        """
        let note = try AppJSON.decode(Note.self, from: minimal)
        XCTAssertEqual(note.id, "A")
        XCTAssertEqual(note.notebook, "工作日志")
        XCTAssertEqual(note.contentFormat, NoteContentFormat.markdown)
        XCTAssertFalse(note.pinned)
        XCTAssertEqual(note.rev, 0)
        XCTAssertNil(note.deletedAt)

        let data = try AppJSON.encode(note)
        let roundTrip = try AppJSON.decode(Note.self, from: data)
        XCTAssertEqual(roundTrip, note)
    }

    func testTodoJSONRoundTrip() throws {
        let todo = Todo(
            id: "B",
            title: "任务",
            notes: "<p>备注</p>",
            status: TodoStatus.doing,
            plannedAt: "2026-02-01T00:00:00Z",
            startedAt: "2026-01-31T12:00:00Z",
            rev: 3
        )
        let data = try AppJSON.encode(todo)
        let decoded = try AppJSON.decode(Todo.self, from: data)
        XCTAssertEqual(decoded, todo)
    }

    func testISO8601UsesUTCSeconds() {
        let date = Date(timeIntervalSince1970: 1_700_000_000)
        XCTAssertEqual(ISO8601.string(from: date), "2023-11-14T22:13:20Z")
        XCTAssertEqual(
            ISO8601.date(from: "2023-11-14T22:13:20Z")?.timeIntervalSince1970 ?? -1,
            1_700_000_000.0
        )
        XCTAssertNil(ISO8601.date(from: "not-a-date"))
    }
}
