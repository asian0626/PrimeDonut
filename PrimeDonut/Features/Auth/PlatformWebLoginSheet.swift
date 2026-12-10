import SwiftUI
#if os(iOS)
@preconcurrency import WebKit

enum WebLoginPlatform: String, Identifiable {
    case netease
    case youtubeMusic

    var id: String { rawValue }

    var startURL: URL {
        switch self {
        case .netease:
            return URL(string: "https://music.163.com/#/login")!
        case .youtubeMusic:
            return URL(string: "https://accounts.google.com/ServiceLogin?service=youtube&continue=https%3A%2F%2Fmusic.youtube.com%2F")!
        }
    }

    var customUserAgent: String {
        switch self {
        case .netease:
            return "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Safari/605.1.15"
        case .youtubeMusic:
            return "Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Mobile/15E148 Safari/604.1"
        }
    }

    var titleKey: String {
        switch self {
        case .netease: return "platform.netease"
        case .youtubeMusic: return "platform.youtubeMusic"
        }
    }
}

struct PlatformWebLoginSheet: View {
    @Environment(AppDependencies.self) private var deps
    @Environment(\.dismiss) private var dismiss

    let mode: WebLoginPlatform
    @State private var currentURL: URL?
    @State private var didCaptureSession = false
    @State private var manualNotice: String?

    var body: some View {
        NavigationStack {
            ZStack(alignment: .bottom) {
                WebLoginWebView(
                    startURL: mode.startURL,
                    userAgent: mode.customUserAgent,
                    currentURL: $currentURL
                )
                .ignoresSafeArea(edges: .bottom)

                if let manualNotice {
                    Text(manualNotice)
                        .font(.footnote.weight(.medium))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 10)
                        .background(Color.black.opacity(0.85), in: Capsule())
                        .padding(.bottom, 16)
                }
            }
            .navigationTitle(deps.l10n.localized(mode.titleKey))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button(deps.l10n.localized("common.cancel")) {
                        dismiss()
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button(deps.l10n.localized("auth.saveSession")) {
                        Task { await checkAndCaptureCookies(forceMessageOnMissing: true) }
                    }
                    .font(.subheadline.weight(.semibold))
                }
            }
            .task(id: mode.id) {
                while !Task.isCancelled && !didCaptureSession {
                    try? await Task.sleep(for: .seconds(1.2))
                    guard !Task.isCancelled else { return }
                    await checkAndCaptureCookies(forceMessageOnMissing: false)
                }
            }
        }
    }

    private func checkAndCaptureCookies(forceMessageOnMissing: Bool) async {
        guard !didCaptureSession else { return }
        let cookies = await WKWebsiteDataStore.default().httpCookieStore.allCookies()

        switch mode {
        case .netease:
            let relevant = cookies.filter { $0.domain.contains("163.com") }
            guard relevant.contains(where: { $0.name == "MUSIC_U" && !$0.value.isEmpty }) else {
                if forceMessageOnMissing {
                    manualNotice = deps.l10n.localized("auth.webLoginPending")
                }
                return
            }
            let header = relevant.map { "\($0.name)=\($0.value)" }.joined(separator: "; ")
            try? deps.keychain.set(header, for: .neteaseCookie)
            didCaptureSession = true
            await deps.refreshAuthStates()
            deps.showToast(deps.l10n.localized("auth.loginSuccess"))
            dismiss()

        case .youtubeMusic:
            let host = currentURL?.host?.lowercased() ?? ""
            let relevant = cookies.filter { $0.domain.contains("youtube.com") || $0.domain.contains("google.com") }
            let ytCookies = cookies.filter { $0.domain.contains("youtube.com") }
            let hasAuthToken = relevant.contains(where: {
                ($0.name == "SAPISID" || $0.name == "__Secure-3PAPISID") && !$0.value.isEmpty
            })
            guard hasAuthToken, (host.contains("music.youtube.com") || forceMessageOnMissing) else {
                if forceMessageOnMissing {
                    manualNotice = deps.l10n.localized("auth.webLoginPending")
                }
                return
            }
            let chosen = ytCookies.isEmpty ? relevant : ytCookies
            let header = chosen.map { "\($0.name)=\($0.value)" }.joined(separator: "; ")
            try? deps.keychain.set(header, for: .youtubeCookie)
            didCaptureSession = true
            await deps.refreshAuthStates()
            deps.showToast(deps.l10n.localized("auth.loginSuccess"))
            dismiss()
        }
    }
}

private struct WebLoginWebView: UIViewRepresentable {
    let startURL: URL
    let userAgent: String
    @Binding var currentURL: URL?

    func makeCoordinator() -> Coordinator {
        Coordinator(parent: self)
    }

    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .default()
        let webView = WKWebView(frame: .zero, configuration: config)
        webView.customUserAgent = userAgent
        webView.navigationDelegate = context.coordinator
        webView.load(URLRequest(url: startURL))
        return webView
    }

    func updateUIView(_ uiView: WKWebView, context: Context) {}

    final class Coordinator: NSObject, WKNavigationDelegate {
        let parent: WebLoginWebView

        init(parent: WebLoginWebView) {
            self.parent = parent
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            Task { @MainActor in
                parent.currentURL = webView.url
            }
        }
    }
}
#endif
