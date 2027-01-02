import SwiftUI

@main
struct RailApp: App {
    @State private var session = Session.shared
    @AppStorage("look") private var look = Look.system
    @Environment(\.scenePhase) private var phase

    init() { NoticeCenter.shared.begin() }

    var body: some Scene {
        WindowGroup {
            MainView()
                .environment(session).environment(session.store).environment(session.library)
                .tint(Style.accent)
                .preferredColorScheme(look.scheme)
                .onChange(of: phase, initial: true) { _, phase in
                    if phase == .active { session.appear() } else if phase == .background { session.store.stop() }
                }
                .onOpenURL { session.open($0) }
        }
    }
}

@MainActor
@Observable
final class Session {
    /// Shortcuts use the same one as the window.
    static let shared = Session()
    let vpn = VPN()
    let library: Library
    private(set) var store: Store
    private(set) var isDemo = false
    private(set) var settings = CoreSettings()
    private(set) var isWorking = false
    /// What the core does now, or will do once it is on.
    var mode: RunMode { store.config?.runMode ?? settings.mode }
    var tab = AppTab(rawValue: UserDefaults.standard.string(forKey: "tab") ?? "") ?? .home
    /// The group whose nodes are open.
    var picking = UserDefaults.standard.string(forKey: "group")
    /// Where on the screen it was tapped, nil for the middle.
    @ObservationIgnored var pickedFrom: CGRect?
    /// What is open inside the last tab.
    var morePath: [MorePage] = UserDefaults.standard.string(forKey: "page").flatMap { MorePage(rawValue: $0) }.map { [$0] } ?? []
    private(set) var automation = Automation()
    /// What may interrupt the user. All of it is written down.
    private(set) var noticesOn = Set((UserDefaults.standard.stringArray(forKey: "notices") ?? []).compactMap(Notice.Kind.init))
    private(set) var notices = NoticeLog(folder: nil)
    private(set) var trustedWiFi = UserDefaults.standard.stringArray(forKey: "trustedWiFi") ?? []
    /// A subscription link from another app, waiting for the user to confirm it.
    var incoming: Incoming?
    struct Incoming: Identifiable { let id = UUID(); var name: String; var url: String }

    init() {
        let demo = ProcessInfo.processInfo.arguments.contains("-demo")
        library = Library(folder: demo ? .temporaryDirectory.appending(path: UUID().uuidString) : .applicationSupportDirectory.appending(path: "profiles"), engine: .app)
        store = Store(api: try! Controller(vpn.server))
        notices = Self.log(demo: demo)
        if let data = UserDefaults.standard.data(forKey: "settings"), let old = try? JSONDecoder().decode(CoreSettings.self, from: data) { settings = old }
        if let data = UserDefaults.standard.data(forKey: "automation"), let old = try? JSONDecoder().decode(Automation.self, from: data) { automation = old }
        setTestURL()
        vpn.changed = { [weak self] in self?.follow() }
        if demo { setDemo(true); showTest(); let library = library; Task { try? await Demo.fill(library) } }
    }

    var isOn: Bool { isDemo || vpn.isOn }

    func appear() {
        Task {
            await vpn.refresh()
            follow()
            await updateDue()
        }
    }

    /// Keeps the live data in step with the VPN, which can also be switched in the system's settings.
    private func follow() {
        guard !isDemo else { return store.start() }
        guard vpn.isOn else { return store.end() }
        guard !isWorking else { return }
        store.start()
        // The app was closed between the start of the tunnel and the configuration.
        Task {
            if (try? await store.api.isLoaded()) == false { await apply() }
            try? await store.api.setNotices(noticesOn)
            await readNotices()
        }
    }

    func setDemo(_ on: Bool) {
        store.end()
        isDemo = on
        store = Store(api: on ? Demo() : try! Controller(vpn.server))
        notices = Self.log(demo: on)
        setTestURL()
        follow()
    }

    func setTestURL() {
        if let data = UserDefaults.standard.data(forKey: "delayTest"), let old = try? JSONDecoder().decode(DelayTest.self, from: data) { store.tests = old }
        // Older versions had a single address.
        else if let url = UserDefaults.standard.string(forKey: "testURL"), !url.isEmpty { store.tests.proxy = url }
        store.closesOnSwitch = settings.extra?.closeOnSwitch ?? false
    }

    /// Only for pictures: a test that is still running.
    func showTest() { if isDemo, UserDefaults.standard.bool(forKey: "slow") { Task { try? await Task.sleep(for: .seconds(1)); store.test(store.allTestable) } } }

    func setTests(_ tests: DelayTest) {
        store.tests = tests
        UserDefaults.standard.set(try? JSONEncoder().encode(tests), forKey: "delayTest")
    }

    // MARK: VPN

    func toggle() async { if isDemo { setDemo(false) } else if vpn.isOn || vpn.isBusy { vpn.stop() } else { await connect() } }

    private func connect() async {
        guard !isWorking else { return }
        guard library.selected != nil else { tab = .profiles; return }
        isWorking = true
        defer { isWorking = false; follow() }
        do {
            // A mistake in the profile shows up before anything is started.
            let (payload, date) = try await compile()
            try await vpn.start(settings.routes ?? .init())
            do {
                try await waitForCore()
                try await store.load(payload)
                // It is kept for starts without the app; the connection is useful without it.
                try? await store.api.setAutomation(automation)
            } catch {
                vpn.stop()
                throw error
            }
            library.setApplied(at: date)
        } catch { store.problem = error.localizedDescription }
    }

    /// The core opens its port a moment after the tunnel is up.
    private func waitForCore() async throws {
        for _ in 0..<20 {
            if (try? await store.api.isLoaded()) != nil { return }
            try await Task.sleep(for: .milliseconds(250))
        }
        do { _ = try await store.api.isLoaded() } catch {
            // In this mode some versions of iOS keep an app away from its own VPN extension.
            if settings.routes?.system == true { throw EngineError(message: L("連不上內核。請到「路由系統服務」關閉「包含所有網絡」，再試一次。")) }
            throw error
        }
    }

    private func compile() async throws -> (String, Date) {
        guard let profile = library.selected else { throw EngineError(message: L("還沒有選擇配置")) }
        let date = Date.now
        return (try await library.compile(profile.id, settings: settings).payload, date)
    }

    /// Gives the running core the latest state of the selected profile. It keeps the old one when the new one is wrong.
    func apply() async {
        guard !isDemo, vpn.isOn, !isWorking else { return }
        isWorking = true
        defer { isWorking = false }
        do {
            let (payload, date) = try await compile()
            try await store.load(payload)
            library.setApplied(at: date)
            store.start()
        } catch { store.problem = error.localizedDescription }
    }

    /// Runs a change in the library, then hands the result to the core when it concerns what is running.
    func change(_ action: () async throws -> Void) async {
        do { try await action() } catch is CancellationError { return } catch { store.problem = error.localizedDescription; return }
        // The last profile was deleted, so there is nothing left to run.
        if library.selected == nil, vpn.isOn { vpn.stop() } else if library.needsApply { await apply() }
    }

    func set(_ change: ConfigChange) async {
        var next = settings
        next.apply(change)
        // The switch must not show something the core refused.
        if isOn { guard await store.apply(change) else { return } }
        if isDemo { return }
        keep(next)
        // The copy for starts without the app still has the old value.
        if vpn.isOn, !library.needsApply, let (payload, _) = try? await compile() { try? await store.api.save(payload) }
    }

    private func keep(_ next: CoreSettings) {
        settings = next
        store.closesOnSwitch = next.extra?.closeOnSwitch ?? false
        UserDefaults.standard.set(try? JSONEncoder().encode(next), forKey: "settings")
    }

    /// For settings that are part of the configuration. Returns false when the configuration does not work with them.
    func setSettings(_ next: CoreSettings) async -> Bool {
        do {
            if let id = library.selected?.id { _ = try await library.compile(id, settings: next) }
            let old = settings
            keep(next)
            guard !isDemo, vpn.isOn else { return true }
            do { try await reload() } catch { keep(old); throw error }
            return true
        } catch { store.problem = error.localizedDescription; return false }
    }

    /// For switches that count at once.
    func edit(_ action: (inout CoreSettings) -> Void) async {
        var next = settings
        action(&next)
        if next != settings { _ = await setSettings(next) }
    }

    private func reload() async throws {
        let (payload, date) = try await compile()
        try await store.load(payload)
        library.setApplied(at: date)
        store.retry()
    }

    func setAutomation(_ next: Automation) async {
        do {
            if isOn { try await store.api.setAutomation(next) }
            automation = next
            UserDefaults.standard.set(try? JSONEncoder().encode(next), forKey: "automation")
        } catch { store.problem = error.localizedDescription }
    }

    // MARK: Notifications

    private static func log(demo: Bool) -> NoticeLog { NoticeLog(folder: demo ? nil : .applicationSupportDirectory.appending(path: "notices")) }

    /// Answers with the kinds that the core tells about, nil when it cannot be asked.
    @discardableResult
    func readNotices() async -> [Notice.Kind]? {
        guard isOn, let report = try? await store.api.notices() else { return nil }
        notices.merge(report.entries)
        return report.kinds
    }
    func setNotice(_ kind: Notice.Kind, _ on: Bool) async {
        var next = noticesOn
        if on { next.insert(kind) } else { next.remove(kind) }
        do {
            if isOn { try await store.api.setNotices(next) }
            noticesOn = next
            if !isDemo { UserDefaults.standard.set(next.map(\.rawValue).sorted(), forKey: "notices") }
        } catch { store.problem = error.localizedDescription }
    }
    func clearNotices() async {
        notices.clear()
        if isOn { try? await store.api.clearNotices() }
    }
    private func note(_ notice: Notice) { for alert in notices.add(notice, on: noticesOn) { NoticeCenter.shared.show(alert) } }

    func setOnDemand(_ on: Bool) async { do { try await vpn.setOnDemand(on, except: trustedWiFi) } catch { store.problem = error.localizedDescription } }
    func setTrustedWiFi(_ names: [String]) async {
        trustedWiFi = names
        UserDefaults.standard.set(names, forKey: "trustedWiFi")
        if vpn.onDemand { await setOnDemand(true) }
    }

    // MARK: Shortcuts

    func turn(on: Bool) async throws {
        if isDemo { setDemo(false) }
        await vpn.refresh()
        guard on != vpn.isOn else { return }
        guard on else { return vpn.stop() }
        // The profiles cannot be read while the phone is locked, but the core has its own copy.
        guard UIApplication.shared.isProtectedDataAvailable else { return try await vpn.start(settings.routes ?? .init(), saved: true) }
        guard library.selected != nil else { throw EngineError(message: L("還沒有選擇配置")) }
        store.problem = nil
        await connect()
        if let problem = store.problem { store.problem = nil; throw EngineError(message: problem) }
    }

    // MARK: Backup

    private static let backedUp = ["settings", "automation", "look", "accent", "iconColor", "delayTest", "sites", "trustedWiFi", "widgets"]
    func backup() throws -> Data {
        var values: [String: Data] = [:]
        for key in Self.backedUp {
            guard let value = UserDefaults.standard.object(forKey: key) else { continue }
            values[key] = try PropertyListSerialization.data(fromPropertyList: [value], format: .binary, options: 0)
        }
        return try library.backup(settings: values)
    }
    func restore(_ data: Data) async throws {
        let values = try library.restore(data)
        for key in Self.backedUp {
            let value = values[key].flatMap { try? PropertyListSerialization.propertyList(from: $0, format: nil) as? [Any] }?.first
            UserDefaults.standard.set(value, forKey: key)
        }
        settings = UserDefaults.standard.data(forKey: "settings").flatMap { try? JSONDecoder().decode(CoreSettings.self, from: $0) } ?? .init()
        automation = UserDefaults.standard.data(forKey: "automation").flatMap { try? JSONDecoder().decode(Automation.self, from: $0) } ?? .init()
        trustedWiFi = UserDefaults.standard.stringArray(forKey: "trustedWiFi") ?? []
        Paint.shared.load()
        setTestURL()
        if vpn.isOn, !isDemo { if library.selected == nil { vpn.stop() } else { await setAutomation(automation); await apply() } }
    }

    func open(_ page: MorePage) { morePath = [page]; tab = .more }

    private func updateDue() async {
        for profile in library.profiles where profile.isDue && !library.busy.contains(profile.id) {
            do {
                try await library.update(profile.id)
                note(Notice(.updated, name: profile.name, resource: .subscription))
            } catch is CancellationError {} catch { note(Notice(.failed, name: profile.name, text: error.localizedDescription, resource: .subscription)) }
        }
        if library.needsApply { await apply() }
    }

    /// clash://install-config?url=…&name=…
    func open(_ link: URL) {
        guard link.host() == "install-config", let items = URLComponents(url: link, resolvingAgainstBaseURL: false)?.queryItems,
              let url = items.first(where: { $0.name == "url" })?.value else { return }
        tab = .profiles
        incoming = Incoming(name: items.first { $0.name == "name" }?.value ?? "", url: url)
    }
}
