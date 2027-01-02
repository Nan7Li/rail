import SwiftUI

enum AppTab: String { case home, proxies, profiles, more }

struct MainView: View {
    @Environment(Session.self) private var session
    @Environment(Store.self) private var store

    var body: some View {
        @Bindable var session = session
        TabView(selection: $session.tab) {
            OverviewView().tabItem { Label(L("首頁"), systemImage: "square.grid.2x2.fill") }.tag(AppTab.home)
            // Nothing can be chosen when everything goes out directly.
            if session.mode != .direct { GroupsView().tabItem { Label(L("代理"), systemImage: "point.topleft.down.to.point.bottomright.curvepath.fill") }.tag(AppTab.proxies) }
            ProfilesView().tabItem { Label(L("配置"), systemImage: "doc.text.fill") }.tag(AppTab.profiles)
            MoreView().tabItem { Label(L("更多"), systemImage: "ellipsis") }.tag(AppTab.more)
        }
        .id(ObjectIdentifier(store))
        .onChange(of: session.mode, initial: true) { _, mode in
            guard mode == .direct else { return }
            session.picking = nil
            if session.tab == .proxies { session.tab = .home }
        }
        .overlay { PickerLayer() }
        .alert(L("操作沒有成功"), isPresented: Binding { store.problem != nil } set: { if !$0 { store.problem = nil } }) {
            Button(L("好")) {}
        } message: { Text(store.problem ?? "") }
    }
}

extension View {
    func panel() -> some View { padding(Space.page).frame(maxWidth: .infinity, alignment: .leading).card() }
}
