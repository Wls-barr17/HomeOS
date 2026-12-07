import SwiftUI
import HomeOSKit
import FirebaseCore
import BackgroundTasks
import Combine

@main
@MainActor
struct HomeOSApp: App {
    @StateObject private var boot = Boot()
    @Environment(\.scenePhase) private var phase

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
        .onChange(of: phase) { _, phase in
            guard phase == .active else {
                if phase == .background { Boot.scheduleBackgroundWork() }
                return
            }
            boot.becameActive()
        }
        // Android's DailyWorker: inventory/monthly-report checks, reminder upkeep and a sync.
        .backgroundTask(.appRefresh(Boot.dailyTask)) { await boot.backgroundRefresh() }
        .backgroundTask(.appRefresh(Boot.syncTask)) { await boot.backgroundRefresh() }
    }
}

/// Creates the container once. A failure shows an error screen instead of crashing.
@MainActor
final class Boot: ObservableObject {
    private(set) var app: AppModel?
    private(set) var error: String?
    let notifier = LocalNotifier()
    private var bag = Set<AnyCancellable>()
    private let uiTesting = ProcessInfo.processInfo.arguments.contains("--uitesting")
    nonisolated static let dailyTask = "com.homeos.homeos.daily"
    nonisolated static let syncTask = "com.homeos.homeos.sync"

    init() {
        Boot.configureFirebaseIfPresent()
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
            let cloud: CloudAuth? = (!uiTesting && FirebaseApp.app() != nil) ? FirebaseCloudAuth() : nil
            let container = try HomeContainer(databasePath: support.appendingPathComponent(dbName).path,
                                              defaults: defaults, filesDirectory: files,
                                              cloud: cloud, remote: cloud == nil ? nil : FirestoreRemote())
            I18n.shared.set(container.language.lang)
            if uiTesting {
                container.signOut()
                try? container.setLanguage(.en)
            }
            let model = AppModel(container: container, appearance: AppearanceStore(defaults: defaults))
            notifier.attach(container)
            notifier.onOpen = { [weak model] target in model?.open(target: target) }
            if container.sessions.current != nil { container.onSessionStarted() }
            app = model
            error = nil
            // Signing in or out: refresh permissions, the reminder schedule and the cloud copy.
            model.$session.dropFirst().removeDuplicates().receive(on: DispatchQueue.main)
                .sink { [weak self] s in if s == nil { self?.notifier.rescheduleAll() } else { self?.becameActive() } }
                .store(in: &bag)
        } catch {
            app = nil
            self.error = (error as? HomeError)?.errorDescription ?? error.localizedDescription
        }
    }

    /// Foreground: notification permission, reminder schedule and a sync (cloud mode).
    func becameActive() {
        guard let container = app?.container, container.sessions.current != nil else { return }
        if !uiTesting { notifier.requestPermission() }
        notifier.rescheduleSoon()
        if let sync = container.sync {
            Task { try? await sync.sync() }
        }
    }

    /// Background refresh: daily checks once per day, reminder upkeep and a sync.
    nonisolated func backgroundRefresh() async {
        await MainActor.run {
            guard let container = self.app?.container, container.sessions.current != nil else { return }
            let today = Dates.today().iso
            let key = "homeos_daily.last_run"
            if UserDefaults.standard.string(forKey: key) != today {
                try? container.runDailyChecks()
                UserDefaults.standard.set(today, forKey: key)
            }
            self.notifier.rescheduleAll()
        }
        if let sync = await MainActor.run(body: { self.app?.container.sync }) { _ = try? await sync.sync() }
        Boot.scheduleBackgroundWork()
    }

    nonisolated static func scheduleBackgroundWork() {
        for (id, delay) in [(dailyTask, 6 * 3600.0), (syncTask, 3600.0)] {
            let request = BGAppRefreshTaskRequest(identifier: id)
            request.earliestBeginDate = Date(timeIntervalSinceNow: delay)
            try? BGTaskScheduler.shared.submit(request)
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
