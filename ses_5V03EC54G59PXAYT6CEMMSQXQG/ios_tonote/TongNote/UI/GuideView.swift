import Foundation
import SwiftUI
import UIKit
import WebKit

struct GuideView: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                BackCircleButton { dismiss() }
                Text("使用说明")
                    .font(.system(size: 17, weight: .bold))
                    .foregroundStyle(TNColor.textPrimary)
                Spacer()
            }
            .padding(.horizontal, 6)
            .padding(.vertical, 3)
            TopBarDivider()
            GuideWebView()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .background(TNColor.background.ignoresSafeArea())
        .toolbar(.hidden, for: .navigationBar)
    }
}

private struct GuideWebView: UIViewRepresentable {
    func makeUIView(context: Context) -> WKWebView {
        let configuration = WKWebViewConfiguration()
        configuration.defaultWebpagePreferences.allowsContentJavaScript = false
        let webView = WKWebView(frame: .zero, configuration: configuration)
        webView.isOpaque = false
        webView.backgroundColor = UIColor(
            red: 245.0 / 255.0,
            green: 245.0 / 255.0,
            blue: 247.0 / 255.0,
            alpha: 1
        )
        webView.scrollView.backgroundColor = webView.backgroundColor
        webView.allowsLinkPreview = false

        let bundled = Bundle.main.url(
            forResource: "index",
            withExtension: "html",
            subdirectory: "guide"
        ) ?? Bundle.main.url(forResource: "index", withExtension: "html")
        if let bundled {
            webView.loadFileURL(
                bundled,
                allowingReadAccessTo: bundled.deletingLastPathComponent()
            )
        }
        return webView
    }

    func updateUIView(_ uiView: WKWebView, context: Context) {}
}
