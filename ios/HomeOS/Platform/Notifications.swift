import Foundation
import Combine
import UserNotifications
import HomeOSKit

/// Local notifications (Android's Notifications + ReminderScheduler + ReminderReceiver):
/// household alerts are shown right away; reminders are scheduled from `reminders.scheduled(from:)`, with
/// "Snooze 1 h" on all of them and "Done" on task reminders. Rescheduled after every write to the reminder table.
final class LocalNotifier: NSObject, Notifier, UNUserNotificationCenterDelegate {
    static let reminderCategory = "homeos.reminder"
    static let taskCategory = "homeos.reminder.task"
    static let snoozeAction = "homeos.snooze"
    static let doneAction = "homeos.done"

    private let center = UNUserNotificationCenter.current()
    private weak var container: HomeContainer?
    /// Opens a notification target ("finance", "tasks"…) in the app.
    var onOpen: ((String?) -> Void)?
    private var bag = Set<AnyCancellable>()
    private let reschedules = PassthroughSubject<Void, Never>()

    func attach(_ container: HomeContainer) {
        self.container = container
        container.notifier = self
        center.delegate = self
        registerCategories()
        container.store.changes
            .filter { $0.contains("reminder") }
            .map { _ in () }
            .merge(with: reschedules)
            .debounce(for: .milliseconds(400), scheduler: DispatchQueue.main)
            .sink { [weak self] in self?.rescheduleAll() }
            .store(in: &bag)
    }

    func requestPermission() {
        center.requestAuthorization(options: [.alert, .sound, .badge]) { [weak self] granted, _ in
            if granted { self?.reschedules.send() }
        }
    }

    func rescheduleSoon() { reschedules.send() }

    private func registerCategories() {
        let snooze = UNNotificationAction(identifier: Self.snoozeAction, title: tr("Posponer 1 h", "Snooze 1 h"))
        let done = UNNotificationAction(identifier: Self.doneAction, title: tr("Hecho", "Done"))
        center.setNotificationCategories([
            UNNotificationCategory(identifier: Self.reminderCategory, actions: [snooze], intentIdentifiers: []),
            UNNotificationCategory(identifier: Self.taskCategory, actions: [snooze, done], intentIdentifiers: []),
        ])
    }

    // MARK: Notifier

    func alert(title: String, body: String, target: String?) {
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default
        content.threadIdentifier = "alerts"
        if let target { content.userInfo = ["target": target] }
        center.add(UNNotificationRequest(identifier: "alert-\(target ?? "home")-\(newId())", content: content, trigger: nil))
    }

    // MARK: Scheduling

    static func target(for source: SourceType?) -> String {
        switch source {
        case .BILL: return "finance"
        case .TASK: return "tasks"
        case .WASTE: return "waste"
        case .LAUNDRY: return "laundry"
        case .MAINTENANCE, .REPAIR: return "maintenance"
        case .INVENTORY: return "inventory"
        default: return "reminders"
        }
    }

    /// Replaces every pending reminder notification with the current schedule. Reminders whose time already passed
    /// are bookkept (`fired`: recurring ones advance, one-shot ones end); if iOS never delivered them, they are shown now.
    func rescheduleAll() {
        guard let container, container.sessions.current != nil else {
            center.removeAllPendingNotificationRequests()
            return
        }
        center.getDeliveredNotifications { [weak self] delivered in
            guard let self else { return }
            let deliveredIds = Set(delivered.map(\.request.identifier))
            let now = Dates.nowMs()
            var requests: [UNNotificationRequest] = []
            do {
                let due = try container.reminders.scheduled(from: now, limit: 60)
                for r in due where r.remindAt <= now && r.recurrenceRule == nil {
                    _ = try container.reminders.fired(r.id)
                    if !deliveredIds.contains(r.id) { requests.append(self.request(r, at: nil)) }
                }
                for r in try container.reminders.scheduled(from: now, limit: 60) where r.remindAt > now {
                    requests.append(self.request(r, at: Date(timeIntervalSince1970: Double(r.remindAt) / 1000)))
                }
            } catch {
                return
            }
            self.center.getPendingNotificationRequests { pending in
                let ours = pending.map(\.identifier).filter { !$0.hasPrefix("alert-") }
                self.center.removePendingNotificationRequests(withIdentifiers: ours)
                requests.forEach { self.center.add($0) }
            }
        }
    }

    private func request(_ r: Reminder, at date: Date?) -> UNNotificationRequest {
        let content = UNMutableNotificationContent()
        content.title = r.title
        if let body = r.body { content.body = body }
        content.sound = .default
        content.threadIdentifier = "reminders"
        content.categoryIdentifier = r.sourceType == .TASK ? Self.taskCategory : Self.reminderCategory
        content.userInfo = ["reminder": r.id, "target": Self.target(for: r.sourceType)]
        let trigger: UNNotificationTrigger?
        if let date {
            var parts = Calendar(identifier: .gregorian).dateComponents(in: TimeZone(identifier: "America/Bogota") ?? .current, from: date)
            parts.nanosecond = nil
            trigger = UNCalendarNotificationTrigger(dateMatching: parts, repeats: false)
        } else {
            trigger = nil
        }
        return UNNotificationRequest(identifier: r.id, content: content, trigger: trigger)
    }

    // MARK: UNUserNotificationCenterDelegate

    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler([.banner, .list, .sound])
        // A reminder delivered while the app is open: bookkeep it and schedule the next occurrence.
        if let id = notification.request.content.userInfo["reminder"] as? String {
            _ = try? container?.reminders.fired(id)
        }
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
                                withCompletionHandler completionHandler: @escaping () -> Void) {
        defer { completionHandler() }
        let info = response.notification.request.content.userInfo
        guard let container, container.sessions.current != nil else { return }
        if let id = info["reminder"] as? String {
            switch response.actionIdentifier {
            case Self.snoozeAction:
                try? container.reminders.snooze(id, minutes: 60)
                return
            case Self.doneAction:
                if let taskId = try? container.reminders.forSourceOf(id) { _ = try? container.tasks.complete(taskId) }
                center.removeDeliveredNotifications(withIdentifiers: [id])
                return
            default:
                _ = try? container.reminders.fired(id)
            }
        }
        let target = info["target"] as? String
        DispatchQueue.main.async { self.onOpen?(target) }
    }
}
