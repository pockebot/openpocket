#if os(iOS)
import EventKitUI
import UIKit
import UniformTypeIdentifiers
import UserNotifications

/// Execute an already reviewed command, never a free-form URL or model payload.
@MainActor enum SystemActions {
    private static let notifications = ReminderPresenter()

    static func installNotifications() {
        let center = UNUserNotificationCenter.current()
        if center.delegate == nil { center.delegate = notifications }
    }

    private static func checkActive() throws {
        try Task.checkCancellation()
        guard UIApplication.shared.applicationState == .active else { throw DeviceIntegration.Failure.notActive }
    }

    static func run(_ command: DeviceIntegration.Command) async throws -> String {
        try checkActive()
        switch command {
        case .calculate(let expression, let copy):
            let result = try PocketPlanner.calculate(expression)
            if copy {
                try checkActive()
                UIPasteboard.general.setItems([[UTType.utf8PlainText.identifier: expression]], options: [
                    .localOnly: true, .expirationDate: Date().addingTimeInterval(120)
                ])
                return "已复制算式，2 分钟内可在系统计算器中粘贴。OpenPocket 计算结果：\(result)。"
            }
            return "\(expression) = \(result)（OpenPocket 本地计算，未操作系统计算器）。"
        case .reminder(let seconds, let body):
            return try await remind(after: seconds, body: body)
        case .map, .shortcut:
            guard let url = command.url else { throw DeviceIntegration.Failure.unsupported }
            try checkActive()
            guard await UIApplication.shared.open(url) else { throw DeviceIntegration.Failure.unavailable }
            if case .shortcut = command { return "已将请求交给快捷指令，请在系统应用中核实是否执行成功。" }
            return "已打开地图链接，请在地图中核实地点与路线。"
        case .event(let date, let title):
            return try presentEvent(date: date, title: title)
        }
    }

    private static func remind(after seconds: Int, body: String) async throws -> String {
        installNotifications()
        let center = UNUserNotificationCenter.current()
        let status = await center.notificationSettings().authorizationStatus
        try checkActive()
        if status == .notDetermined {
            guard try await center.requestAuthorization(options: [.alert, .sound]) else {
                throw DeviceIntegration.Failure.denied
            }
            // The permission alert may complete just before the active callback.
            for _ in 0..<10 {
                guard UIApplication.shared.applicationState == .inactive else { break }
                try await Task.sleep(nanoseconds: 100_000_000)
            }
        } else if status != .authorized && status != .provisional && status != .ephemeral {
            throw DeviceIntegration.Failure.denied
        }

        let content = UNMutableNotificationContent()
        content.title = "OpenPocket 提醒"
        content.body = body
        content.sound = .default
        let id = "openpocket.reminder." + UUID().uuidString
        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: TimeInterval(seconds), repeats: false)
        let request = UNNotificationRequest(identifier: id, content: content, trigger: trigger)
        try checkActive()
        try await center.add(request)
        if Task.isCancelled {
            center.removePendingNotificationRequests(withIdentifiers: [id])
            throw CancellationError()
        }
        return "已安排 \(seconds) 秒后的本机通知，实际显示取决于系统通知与专注模式设置。"
    }

    // iOS 17+: the system editor owns the save/cancel decision. We do not
    // request read permission or discover the user's calendars or events.
    private static func presentEvent(date: Date, title: String) throws -> String {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
            .filter { $0.activationState == .foregroundActive }
        guard scenes.count == 1, let host = scenes[0].keyWindow?.rootViewController,
              host.presentedViewController == nil else { throw DeviceIntegration.Failure.notActive }
        let store = EKEventStore()
        let event = EKEvent(eventStore: store)
        event.title = title
        event.startDate = date
        event.endDate = date.addingTimeInterval(1800)
        let editor = EKEventEditViewController()
        editor.eventStore = store
        editor.event = event
        editor.editViewDelegate = EventDismissal.shared
        try checkActive()
        host.present(editor, animated: true)
        return "已请求打开日历草稿，请在编辑器中保存或取消。OpenPocket 未直接写入日历。"
    }
}

private final class ReminderPresenter: NSObject, UNUserNotificationCenterDelegate {
    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification
    ) async -> UNNotificationPresentationOptions {
        [.banner, .sound, .list]
    }
}

@MainActor private final class EventDismissal: NSObject, @preconcurrency EKEventEditViewDelegate {
    static let shared = EventDismissal()

    func eventEditViewController(_ controller: EKEventEditViewController, didCompleteWith action: EKEventEditViewAction) {
        controller.dismiss(animated: true)
    }
}
#endif
