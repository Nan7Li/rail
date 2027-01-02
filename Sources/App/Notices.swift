import SwiftUI
import UserNotifications

/// The app's side of notifications. The tunnel sends its own with the same permission.
final class NoticeCenter: NSObject, UNUserNotificationCenterDelegate, Sendable {
    static let shared = NoticeCenter()
    private var center: UNUserNotificationCenter { .current() }

    func begin() { center.delegate = self }

    func status() async -> UNAuthorizationStatus { await center.notificationSettings().authorizationStatus }
    /// The system asks only the first time.
    func ask() async -> Bool { (try? await center.requestAuthorization(options: [.alert])) ?? false }

    func show(_ alert: NoticeBook.Alert) {
        let content = UNMutableNotificationContent()
        (content.title, content.body) = (alert.title, alert.text)
        center.add(UNNotificationRequest(identifier: alert.id, content: content, trigger: nil))
    }

    // On the main thread, because the system goes on there when these return.
    @MainActor func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification) async -> UNNotificationPresentationOptions { [.banner, .list] }
    @MainActor func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async { Session.shared.open(.notifications) }
}

extension Notice.Kind {
    var title: String { switch self { case .group: L("代理組換節點"); case .script: L("腳本通知"); case .resource: L("規則和訂閱更新"); case .network: L("網絡切換") } }
    var hint: String {
        switch self {
        case .group: L("自動測速、故障轉移或網絡場景換了節點。")
        case .script: L("模組裡的腳本發出的訊息。")
        case .resource: L("規則集、節點列表、模組或訂閱更新了，或更新失敗。")
        case .network: L("在 Wi-Fi 和行動網絡之間切換。")
        }
    }
    var icon: String { switch self { case .group: "arrow.triangle.2.circlepath"; case .script: "curlybraces"; case .resource: "arrow.down.circle"; case .network: "antenna.radiowaves.left.and.right" } }
}

struct NoticesView: View {
    @Environment(Session.self) private var session
    @Environment(\.openURL) private var openURL
    @Environment(\.scenePhase) private var phase
    @State private var status = UNAuthorizationStatus.notDetermined
    /// The kinds that the running core tells about, nil while it is off.
    @State private var kinds: [Notice.Kind]?

    var body: some View {
        let recent = session.notices.entries.prefix(3)
        Form {
            if status == .denied {
                Section {
                    Button(L("打開系統設定")) { if let url = URL(string: UIApplication.openNotificationSettingsURLString) { openURL(url) } }
                } footer: { Text(L("系統不允許 Rail 顯示通知。請先在系統設定允許，再回來開啟。")) }
            }
            Section { ForEach(Notice.Kind.allCases, id: \.self) { row($0) } } header: { Text(L("什麼時候提醒")) } footer: {
                Text(L("沒有開啟的項目不會打擾你，但仍會留在記錄裡。同一件事短時間內重複發生，只提醒一次。訂閱只在打開 Rail 時更新。"))
            }
            Section(L("最近的記錄")) {
                if recent.isEmpty { Text(L("還沒有記錄")).foregroundStyle(Style.quiet) } else {
                    ForEach(recent) { NoticeRow(notice: $0) }
                    NavigationLink(L("全部記錄")) { NoticeHistory() }
                }
            }
        }
        .settings(MorePage.notifications.title)
        // The permission can have changed in the system's settings.
        .task(id: phase) { if phase == .active { status = await NoticeCenter.shared.status() } }
        .followsNotices { kinds = $0 }
    }

    private func row(_ kind: Notice.Kind) -> some View {
        let missing = kinds.map { !$0.contains(kind) } ?? false
        return Toggle(isOn: Binding { session.noticesOn.contains(kind) && status != .denied && !missing } set: { on in Task { await set(kind, on) } }) {
            HStack(spacing: 14) {
                NoticeIcon(kind: kind)
                VStack(alignment: .leading, spacing: 2) { Text(kind.title); Text(missing ? L("目前的內核不提供這項消息。") : kind.hint).font(.caption).foregroundStyle(Style.quiet) }
            }
        }
        .disabled(missing)
    }
    /// The permission is asked for when something needs it, not before.
    private func set(_ kind: Notice.Kind, _ on: Bool) async {
        if on, !session.isDemo {
            let allowed = await NoticeCenter.shared.ask()
            status = await NoticeCenter.shared.status()
            guard allowed else { return }
        }
        await session.setNotice(kind, on)
    }
}

private struct NoticeIcon: View {
    let kind: Notice.Kind
    var body: some View {
        Image(systemName: kind.icon).font(.subheadline.weight(.semibold)).foregroundStyle(Style.icon).frame(width: 34, height: 34).background(Style.iconFill.opacity(0.13), in: .circle).accessibilityHidden(true)
    }
}

private struct NoticeRow: View {
    let notice: Notice
    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            NoticeIcon(kind: notice.kind)
            VStack(alignment: .leading, spacing: 3) {
                HStack(alignment: .firstTextBaseline) {
                    Text(notice.title).font(.subheadline.weight(.medium)).foregroundStyle(Style.text).lineLimit(1)
                    Spacer(minLength: 8)
                    Text(Date(timeIntervalSince1970: notice.time), format: .dateTime.hour().minute()).font(.caption.monospacedDigit()).foregroundStyle(Style.quiet)
                }
                if !notice.detail.isEmpty { Text(notice.detail).font(.footnote).foregroundStyle(notice.event == .failed ? Style.bad : Style.quiet) }
                if notice.count > 1 || !notice.told {
                    HStack(spacing: 6) {
                        if notice.count > 1 { Tag(text: L("共 \(notice.count) 次")) }
                        if !notice.told { Tag(text: L("沒有提醒")) }
                    }
                }
            }
        }
        .padding(.vertical, 2).accessibilityElement(children: .combine)
    }
}

private struct NoticeHistory: View {
    @Environment(Session.self) private var session
    @State private var kind: Notice.Kind?
    @State private var clearing = false

    var body: some View {
        let entries = session.notices.entries.filter { kind == nil || $0.kind == kind }
        let days = Dictionary(grouping: entries) { Calendar.current.startOfDay(for: Date(timeIntervalSince1970: $0.time)) }
        List {
            ForEach(days.keys.sorted(by: >), id: \.self) { day in
                Section(day.formatted(date: .abbreviated, time: .omitted)) { ForEach(days[day] ?? []) { NoticeRow(notice: $0) } }
            }
            if !entries.isEmpty { Section {} footer: { Text(L("每種最多保留 \(NoticeBook.limit) 條，只存在這部手機。網址、密碼和金鑰會先去掉。")) } }
        }
        .surface()
        .overlay { if entries.isEmpty { ContentUnavailableView(L("還沒有記錄"), systemImage: "bell") } }
        .navigationTitle(L("通知記錄")).navigationBarTitleDisplayMode(.inline)
        .toolbar {
            Menu {
                Picker(L("只看"), selection: $kind) {
                    Text(L("全部")).tag(Notice.Kind?.none)
                    ForEach(Notice.Kind.allCases, id: \.self) { Text($0.title).tag(Notice.Kind?.some($0)) }
                }
                Button(L("清空記錄"), systemImage: "trash", role: .destructive) { clearing = true }.disabled(session.notices.entries.isEmpty)
            } label: { Image(systemName: "line.3.horizontal.decrease.circle") }.accessibilityLabel(L("篩選和清空"))
        }
        .confirmationDialog(L("清空所有通知記錄？"), isPresented: $clearing, titleVisibility: .visible) { Button(L("清空"), role: .destructive) { Task { await session.clearNotices() } } }
        .followsNotices { _ in }
    }
}

private extension View {
    /// Reads what the tunnel wrote down while the page is open.
    func followsNotices(_ found: @escaping ([Notice.Kind]?) -> Void) -> some View { modifier(FollowsNotices(found: found)) }
}
private struct FollowsNotices: ViewModifier {
    @Environment(Session.self) private var session
    @Environment(Store.self) private var store
    let found: ([Notice.Kind]?) -> Void
    func body(content: Content) -> some View {
        content.task(id: store.isOnline) { while !Task.isCancelled { found(await session.readNotices()); try? await Task.sleep(for: .seconds(5)) } }
    }
}
