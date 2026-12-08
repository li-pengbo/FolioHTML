import SwiftUI
import HTMLReaderCore

@main
struct FolioHTMLApp: App {
    @State private var appState = AppState()

    init() {
        WebViewPrewarmer.shared.prepare()
    }

    var body: some Scene {
        WindowGroup {
            LibraryView(appState: appState)
                .onOpenURL { incomingURL in
                    appState.handleIncomingURL(incomingURL)
                }
        }
    }
}
