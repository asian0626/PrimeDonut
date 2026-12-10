import SwiftUI
import MusicKit
import CoreImage.CIFilterBuiltins
#if canImport(UIKit)
import UIKit
#endif

struct PlatformAuthSheet: View {
    @Environment(AppDependencies.self) private var deps
    @Environment(\.dismiss) private var dismiss

    var showDismissToolbar: Bool = true

    var body: some View {
        NavigationStack {
            PlatformAuthContentView()
                .background(Color.black.ignoresSafeArea())
                .navigationTitle(deps.l10n.localized("settings.accounts.title"))
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    if showDismissToolbar {
                        ToolbarItem(placement: .topBarTrailing) {
                            Button(deps.l10n.localized("common.done")) {
                                dismiss()
                            }
                        }
                    }
                }
        }
    }
}

struct PlatformAuthContentView: View {
    @Environment(AppDependencies.self) private var deps

    @State private var appleStatus: MusicAuthorization.Status = MusicAuthorization.currentStatus
    #if os(iOS)
    @State private var webLoginPlatform: WebLoginPlatform?
    @State private var spotifyCoordinator = SpotifyOAuthCoordinator()
    #endif
    @State private var showQRSection = false
    @State private var qrSession: NetEaseQRSession?
    @State private var qrStatusKey: String?
    @State private var qrCustomMessage: String?
    @State private var qrPollTask: Task<Void, Never>?

    @State private var showAdvancedSecrets = false
    @State private var neteaseGatewayInput = ""
    @State private var youtubeKeyInput = ""
    @State private var spotifyClientIDInput = ""
    @State private var spotifySecretInput = ""
    @State private var authErrorText: String?

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                if let authErrorText {
                    Text(authErrorText)
                        .font(.caption)
                        .foregroundStyle(.red)
                        .padding(12)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .beansCard(cornerRadius: 14)
                }

                neteaseCard
                spotifyCard
                youtubeCard
                appleMusicCard
                advancedDisclosure
            }
            .padding()
        }
        .background(Color.black.ignoresSafeArea())
        #if os(iOS)
        .sheet(item: $webLoginPlatform) { mode in
            PlatformWebLoginSheet(mode: mode)
                .environment(deps)
        }
        #endif
        .onAppear {
            neteaseGatewayInput = (try? deps.keychain.get(.neteaseGatewayBaseURL)) ?? ""
            appleStatus = MusicAuthorization.currentStatus
            Task { await deps.refreshAuthStates() }
        }
        .onDisappear {
            qrPollTask?.cancel()
            qrPollTask = nil
        }
    }

    private var neteaseCard: some View {
        let profile = deps.connectedProfiles[.netease]
        let isLoggedIn = deps.isPlatformLoggedIn(.netease)

        return VStack(alignment: .leading, spacing: 14) {
            platformHeader(
                platform: .netease,
                title: deps.l10n.localized("platform.netease"),
                subtitle: isLoggedIn ? (profile?.nickname ?? deps.l10n.localized("settings.accounts.configured")) : deps.l10n.localized("auth.neteaseSubtitle"),
                isConnected: isLoggedIn
            )

            if isLoggedIn {
                Button(role: .destructive) {
                    Task {
                        qrPollTask?.cancel()
                        qrSession = nil
                        await deps.signOut(platform: .netease)
                    }
                } label: {
                    Text(deps.l10n.localized("settings.accounts.signOut"))
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 10)
                        .background(Color.red.opacity(0.16), in: Capsule())
                }
                .buttonStyle(.plain)
            } else {
                HStack(spacing: 10) {
                    #if os(iOS)
                    Button {
                        webLoginPlatform = .netease
                    } label: {
                        Text(deps.l10n.localized("auth.webLogin"))
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.black)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 11)
                            .background(deps.configStore.theme.resolvedAccentColor, in: Capsule())
                    }
                    .buttonStyle(.plain)
                    #endif

                    Button {
                        showQRSection.toggle()
                        if showQRSection {
                            startQRLogin()
                        } else {
                            qrPollTask?.cancel()
                        }
                    } label: {
                        Text(deps.l10n.localized("settings.accounts.neteaseQRLogin"))
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(.white)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 11)
                            .background(Color.white.opacity(0.1), in: Capsule())
                    }
                    .buttonStyle(.plain)
                }

                if showQRSection {
                    VStack(spacing: 10) {
                        if let qrSession {
                            qrCodeImageView(from: qrSession.qrURLString)
                        }
                        if let qrStatusKey {
                            Text(deps.l10n.localized(qrStatusKey))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        } else if let qrCustomMessage {
                            Text(qrCustomMessage)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.top, 6)
                }
            }
        }
        .padding(16)
        .beansCard()
    }

    private var spotifyCard: some View {
        let profile = deps.connectedProfiles[.spotify]
        let isLoggedIn = deps.isPlatformLoggedIn(.spotify)

        return VStack(alignment: .leading, spacing: 14) {
            platformHeader(
                platform: .spotify,
                title: deps.l10n.localized("platform.spotify"),
                subtitle: isLoggedIn ? (profile?.nickname ?? deps.l10n.localized("settings.accounts.configured")) : deps.l10n.localized("auth.spotifySubtitle"),
                isConnected: isLoggedIn
            )

            if isLoggedIn {
                Button(role: .destructive) {
                    Task { await deps.signOut(platform: .spotify) }
                } label: {
                    Text(deps.l10n.localized("settings.accounts.signOut"))
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 10)
                        .background(Color.red.opacity(0.16), in: Capsule())
                }
                .buttonStyle(.plain)
            } else {
                #if os(iOS)
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 10) {
                        Button {
                            Task {
                                authErrorText = nil
                                do {
                                    let openedApp = try await spotifyCoordinator.authorizeViaSpotifyApp(using: deps.spotifyProvider)
                                    if !openedApp {
                                        await deps.refreshAuthStates()
                                        deps.showToast(deps.l10n.localized("auth.loginSuccess"))
                                    }
                                } catch {
                                    authErrorText = error.localizedDescription
                                }
                            }
                        } label: {
                            Text(deps.l10n.localized("auth.spotifyAppLogin"))
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(.black)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 11)
                                .background(Color(red: 0.11, green: 0.73, blue: 0.33), in: Capsule())
                        }
                        .buttonStyle(.plain)

                        Button {
                            Task {
                                authErrorText = nil
                                do {
                                    try await spotifyCoordinator.authorizeViaWeb(using: deps.spotifyProvider)
                                    await deps.refreshAuthStates()
                                    deps.showToast(deps.l10n.localized("auth.loginSuccess"))
                                } catch {
                                    authErrorText = error.localizedDescription
                                }
                            }
                        } label: {
                            Text(deps.l10n.localized("auth.webLogin"))
                                .font(.subheadline.weight(.medium))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 14)
                                .padding(.vertical, 11)
                                .background(Color.white.opacity(0.1), in: Capsule())
                        }
                        .buttonStyle(.plain)
                    }

                    Button {
                        UIPasteboard.general.string = "primedonut://spotify-callback"
                        deps.showToast(deps.l10n.localized("common.copied"))
                    } label: {
                        Text(deps.l10n.localized("auth.spotifyRedirectHint"))
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.leading)
                    }
                    .buttonStyle(.plain)

                    Button {
                        UIPasteboard.general.string = "com.personal.primedonut"
                        deps.showToast(deps.l10n.localized("common.copied"))
                    } label: {
                        Text(deps.l10n.localized("auth.spotifyBundleIDHint"))
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.leading)
                    }
                    .buttonStyle(.plain)
                }
                #endif
            }
        }
        .padding(16)
        .beansCard()
    }

    private var youtubeCard: some View {
        let profile = deps.connectedProfiles[.youtubeMusic]
        let isLoggedIn = deps.isPlatformLoggedIn(.youtubeMusic)

        return VStack(alignment: .leading, spacing: 14) {
            platformHeader(
                platform: .youtubeMusic,
                title: deps.l10n.localized("platform.youtubeMusic"),
                subtitle: isLoggedIn ? (profile?.nickname ?? deps.l10n.localized("settings.accounts.configured")) : deps.l10n.localized("auth.youtubeSubtitle"),
                isConnected: isLoggedIn
            )

            if isLoggedIn {
                Button(role: .destructive) {
                    Task { await deps.signOut(platform: .youtubeMusic) }
                } label: {
                    Text(deps.l10n.localized("settings.accounts.signOut"))
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 10)
                        .background(Color.red.opacity(0.16), in: Capsule())
                }
                .buttonStyle(.plain)
            } else {
                #if os(iOS)
                Button {
                    webLoginPlatform = .youtubeMusic
                } label: {
                    Text(deps.l10n.localized("auth.youtubeLogin"))
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 11)
                        .background(Color(red: 0.92, green: 0.14, blue: 0.18), in: Capsule())
                }
                .buttonStyle(.plain)
                #endif
            }
        }
        .padding(16)
        .beansCard()
    }

    private var appleMusicCard: some View {
        let isAuthorized = appleStatus == .authorized || deps.appleMusicAuthorized

        return VStack(alignment: .leading, spacing: 14) {
            platformHeader(
                platform: .appleMusic,
                title: deps.l10n.localized("platform.appleMusic"),
                subtitle: isAuthorized ? deps.l10n.localized("settings.accounts.configured") : deps.l10n.localized("auth.appleMusicSubtitle"),
                isConnected: isAuthorized
            )

            if !isAuthorized {
                Button {
                    Task {
                        appleStatus = await deps.appleMusicProvider.requestAuthorization()
                        await deps.refreshAuthStates()
                        if appleStatus == .authorized {
                            deps.showToast(deps.l10n.localized("auth.loginSuccess"))
                        } else {
                            deps.showToast(deps.l10n.localized("auth.appleMusicRestricted"))
                        }
                    }
                } label: {
                    Text(deps.l10n.localized("settings.accounts.appleMusicAuth"))
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 11)
                        .background(Color(red: 0.98, green: 0.21, blue: 0.34), in: Capsule())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(16)
        .beansCard()
    }

    private var advancedDisclosure: some View {
        DisclosureGroup(deps.l10n.localized("auth.advancedConfig"), isExpanded: $showAdvancedSecrets) {
            VStack(alignment: .leading, spacing: 10) {
                TextField(deps.l10n.localized("settings.accounts.neteaseGateway"), text: $neteaseGatewayInput)
                    .textFieldStyle(.roundedBorder)
                    .autocorrectionDisabled()
                SecureField(deps.l10n.localized("settings.accounts.youtubeAPIKey"), text: $youtubeKeyInput)
                    .textFieldStyle(.roundedBorder)
                TextField(deps.l10n.localized("settings.accounts.spotifyClientID"), text: $spotifyClientIDInput)
                    .textFieldStyle(.roundedBorder)
                    .autocorrectionDisabled()
                SecureField(deps.l10n.localized("settings.accounts.spotifyClientSecret"), text: $spotifySecretInput)
                    .textFieldStyle(.roundedBorder)

                Button(deps.l10n.localized("common.save")) {
                    let trimmedGateway = neteaseGatewayInput.trimmingCharacters(in: .whitespacesAndNewlines)
                    if trimmedGateway.isEmpty {
                        try? deps.keychain.delete(.neteaseGatewayBaseURL)
                    } else {
                        try? deps.keychain.set(trimmedGateway, for: .neteaseGatewayBaseURL)
                    }
                    if !youtubeKeyInput.isEmpty { try? deps.keychain.set(youtubeKeyInput, for: .youtubeAPIKey) }
                    if !spotifyClientIDInput.isEmpty { try? deps.keychain.set(spotifyClientIDInput, for: .spotifyClientID) }
                    if !spotifySecretInput.isEmpty { try? deps.keychain.set(spotifySecretInput, for: .spotifyClientSecret) }
                    youtubeKeyInput = ""
                    spotifyClientIDInput = ""
                    spotifySecretInput = ""
                    deps.showToast(deps.l10n.localized("common.save"))
                }
                .buttonStyle(.borderedProminent)
                .tint(deps.configStore.theme.resolvedAccentColor)
            }
            .padding(.top, 10)
        }
        .tint(.secondary)
        .padding(16)
        .beansCard()
    }

    private func platformHeader(
        platform: MusicPlatform,
        title: String,
        subtitle: String,
        isConnected: Bool
    ) -> some View {
        HStack(spacing: 12) {
            BeansPlatformIconBadge(platform: platform, size: 38)

            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.headline)
                    .foregroundStyle(.white)
                Text(subtitle)
                    .font(.caption)
                    .foregroundStyle(isConnected ? Color.green : Color.secondary)
                    .lineLimit(1)
            }
            Spacer()
            if isConnected {
                Image(systemName: "checkmark.circle.fill")
                    .foregroundStyle(.green)
                    .font(.title3)
            }
        }
    }

    @ViewBuilder
    private func qrCodeImageView(from text: String) -> some View {
        #if canImport(UIKit)
        if let cgImage = generateQRCode(from: text) {
            Image(uiImage: UIImage(cgImage: cgImage))
                .interpolation(.none)
                .resizable()
                .scaledToFit()
                .frame(width: 160, height: 160)
                .padding(8)
                .background(Color.white, in: RoundedRectangle(cornerRadius: 12))
        }
        #endif
    }

    private func generateQRCode(from string: String) -> CGImage? {
        let context = CIContext()
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(string.utf8)
        filter.correctionLevel = "M"
        guard let output = filter.outputImage else { return nil }
        let scaled = output.transformed(by: CGAffineTransform(scaleX: 8, y: 8))
        return context.createCGImage(scaled, from: scaled.extent)
    }

    private func startQRLogin() {
        qrPollTask?.cancel()
        qrStatusKey = "settings.accounts.qrWaitingScan"
        qrCustomMessage = nil

        qrPollTask = Task { @MainActor in
            do {
                let session = try await deps.neteaseProvider.createQRSession()
                guard !Task.isCancelled else { return }
                qrSession = session
                for _ in 0..<45 {
                    try await Task.sleep(for: .seconds(2))
                    guard !Task.isCancelled else { return }
                    let status = try await deps.neteaseProvider.checkQRSession(unikey: session.unikey)
                    switch status {
                    case .expired:
                        qrStatusKey = "settings.accounts.qrExpired"
                        return
                    case .waitingScan:
                        qrStatusKey = "settings.accounts.qrWaitingScan"
                    case .waitingConfirm(let nick):
                        if let nick, !nick.isEmpty {
                            qrStatusKey = nil
                            qrCustomMessage = "\(deps.l10n.localized("settings.accounts.qrWaitingConfirm")) (\(nick))"
                        } else {
                            qrStatusKey = "settings.accounts.qrWaitingConfirm"
                        }
                    case .authorized:
                        qrStatusKey = "settings.accounts.configured"
                        await deps.refreshAuthStates()
                        deps.showToast(deps.l10n.localized("auth.loginSuccess"))
                        return
                    }
                }
            } catch is CancellationError {
                return
            } catch {
                qrStatusKey = nil
                qrCustomMessage = error.localizedDescription
            }
        }
    }
}
