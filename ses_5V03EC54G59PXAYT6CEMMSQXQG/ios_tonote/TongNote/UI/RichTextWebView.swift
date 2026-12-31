import Combine
import Foundation
import SwiftUI
import WebKit

@MainActor
final class RichTextEditorController: ObservableObject {
    weak var webView: WKWebView?

    func evaluateJavaScript(_ script: String) async -> String? {
        guard let webView else { return nil }
        return await withCheckedContinuation { (continuation: CheckedContinuation<String?, Never>) in
            webView.evaluateJavaScript(script) { result, error in
                if let error {
                    print("[TongNote] 编辑器脚本失败：\(error.localizedDescription)")
                    continuation.resume(returning: nil)
                    return
                }
                if let string = result as? String {
                    continuation.resume(returning: string)
                } else if let number = result as? NSNumber {
                    continuation.resume(returning: number.stringValue)
                } else {
                    continuation.resume(returning: "")
                }
            }
        }
    }

    func captureBody(command: String? = nil) async -> String? {
        let script: String
        if let command {
            script = "(function(){ \(command) return document.body.innerHTML; })()"
        } else {
            script = "document.body.innerHTML"
        }
        return await evaluateJavaScript(script)
    }
}

struct RichTextWebView: UIViewRepresentable {
    let html: String
    let editable: Bool
    let reloadToken: Int
    let rootURL: URL
    let htmlFileURL: URL
    let controller: RichTextEditorController
    let onEdited: () -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(
            controller: controller,
            rootURL: rootURL,
            htmlFileURL: htmlFileURL,
            onEdited: onEdited
        )
    }

    func makeUIView(context: Context) -> WKWebView {
        let configuration = WKWebViewConfiguration()
        configuration.defaultWebpagePreferences.allowsContentJavaScript = true
        configuration.userContentController.add(context.coordinator, name: "tonote")

        let webView = WKWebView(frame: .zero, configuration: configuration)
        webView.navigationDelegate = context.coordinator
        webView.isOpaque = false
        webView.backgroundColor = .white
        webView.scrollView.backgroundColor = .white
        webView.scrollView.keyboardDismissMode = .interactive
        webView.allowsLinkPreview = false
        controller.webView = webView
        context.coordinator.load(
            html: html,
            editable: editable,
            token: reloadToken,
            in: webView
        )
        return webView
    }

    func updateUIView(_ uiView: WKWebView, context: Context) {
        context.coordinator.onEdited = onEdited
        controller.webView = uiView
        if context.coordinator.lastToken != reloadToken
            || context.coordinator.lastEditable != editable {
            context.coordinator.load(
                html: html,
                editable: editable,
                token: reloadToken,
                in: uiView
            )
        }
    }

    static func dismantleUIView(_ uiView: WKWebView, coordinator: Coordinator) {
        uiView.configuration.userContentController.removeScriptMessageHandler(forName: "tonote")
        if coordinator.controller.webView === uiView {
            coordinator.controller.webView = nil
        }
    }

    @MainActor
    final class Coordinator: NSObject, WKScriptMessageHandler, WKNavigationDelegate {
        let controller: RichTextEditorController
        let rootURL: URL
        let htmlFileURL: URL
        var onEdited: () -> Void
        var lastToken: Int?
        var lastEditable: Bool?

        init(
            controller: RichTextEditorController,
            rootURL: URL,
            htmlFileURL: URL,
            onEdited: @escaping () -> Void
        ) {
            self.controller = controller
            self.rootURL = rootURL
            self.htmlFileURL = htmlFileURL
            self.onEdited = onEdited
        }

        func load(html: String, editable: Bool, token: Int, in webView: WKWebView) {
            lastToken = token
            lastEditable = editable
            let document = EditorHTMLBuilder.build(body: html, editable: editable)
            do {
                try document.write(to: htmlFileURL, atomically: true, encoding: .utf8)
                webView.loadFileURL(htmlFileURL, allowingReadAccessTo: rootURL)
            } catch {
                print("[TongNote] 编辑器页面写入失败：\(error.localizedDescription)")
            }
        }

        nonisolated func userContentController(
            _ userContentController: WKUserContentController,
            didReceive message: WKScriptMessage
        ) {
            guard message.name == "tonote",
                  let value = message.body as? String,
                  value == "edited" else {
                return
            }
            Task { @MainActor [weak self] in
                self?.onEdited()
            }
        }
    }
}
