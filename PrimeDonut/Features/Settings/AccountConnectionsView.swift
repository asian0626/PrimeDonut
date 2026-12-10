import SwiftUI

struct AccountConnectionsView: View {
    @Environment(AppDependencies.self) private var deps

    var body: some View {
        PlatformAuthContentView()
            .navigationTitle(deps.l10n.localized("settings.accounts.title"))
            .navigationBarTitleDisplayMode(.inline)
    }
}
