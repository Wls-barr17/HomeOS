import SwiftUI
import HomeOSKit
import FirebaseCore

@main
@MainActor
struct HomeOSApp: App {
    @StateObject private var boot = Boot()

    var body: some Scene {
        WindowGroup {
            if let app = boot.app {
                RootView()
                    .environmentObject(app)
                    .environmentObject(app.appearance)
                    .onOpenURL { url in app.open(target: url.host()) }
            } else {
                BootErrorView(message: boot.error ?? "")
            }
        }
    }
}

/// Creates the container once. A failure shows an error screen instead of crashing.
@MainActor
final class Boot: ObservableObject {
    let app: AppModel?
    let error: String?

    init() {
        Boot.configureFirebaseIfPresent()
        let uiTesting = ProcessInfo.processInfo.arguments.contains("--uitesting")
        let defaults = uiTesting ? (UserDefaults(suiteName: "uitesting") ?? .standard) : .standard
        if uiTesting { defaults.removePersistentDomain(forName: "uitesting") }
        do {
            let fm = FileManager.default
            let support = try fm.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
                .appendingPathComponent("HomeOS", isDirectory: true)
            let files = support.appendingPathComponent("files", isDirectory: true)
            try fm.createDirectory(at: files, withIntermediateDirectories: true)
            let dbName = uiTesting ? "homeos-uitest.sqlite" : "homeos.sqlite"
            if uiTesting { try? fm.removeItem(at: support.appendingPathComponent(dbName)) }
            let container = try HomeContainer(databasePath: support.appendingPathComponent(dbName).path,
                                              defaults: defaults, filesDirectory: files)
            if uiTesting {
                container.signOut()
                try? container.setLanguage(.en)
            }
            app = AppModel(container: container, appearance: AppearanceStore(defaults: defaults))
            error = nil
        } catch {
            app = nil
            self.error = (error as? HomeError)?.errorDescription ?? error.localizedDescription
        }
    }

    /// Firebase is optional: it is configured only when GoogleService-Info.plist is bundled (cloud mode).
    private static func configureFirebaseIfPresent() {
        guard Bundle.main.path(forResource: "GoogleService-Info", ofType: "plist") != nil, FirebaseApp.app() == nil else { return }
        FirebaseApp.configure()
    }
}

private struct BootErrorView: View {
    let message: String
    var body: some View {
        VStack(spacing: 12) {
            Image(systemName: "exclamationmark.triangle.fill").font(.largeTitle).foregroundStyle(StatusColors.warning)
            Text(tr("No se pudo abrir HomeOS", "Couldn't open HomeOS")).font(.headline)
            Text(message).font(.footnote).foregroundStyle(StatusColors.muted).multilineTextAlignment(.center)
        }
        .padding(32)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(hex: 0x0D1117).ignoresSafeArea())
        .foregroundStyle(Color(hex: 0xF0F6FC))
        .preferredColorScheme(.dark)
    }
}
