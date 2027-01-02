import SwiftUI

extension View {
    /// The page behind a list or a form.
    func surface() -> some View { scrollContentBackground(.hidden).background(Style.page.ignoresSafeArea()).toggleStyle(SwitchToggleStyle(tint: Style.toggle)) }
}

/// A form inside a sheet. The system makes the rows of a sheet lighter in the dark, Rail's cards look the same everywhere.
struct SheetForm<Content: View>: View {
    @ViewBuilder let content: Content
    var body: some View { Form { Group { content }.listRowBackground(Style.card) }.surface() }
}

/// What a page shows until there is a subscription. The page owns the sheets, because this card is gone as soon as one is added.
struct StartCard: View {
    let add: () -> Void
    let scan: () -> Void
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(L("先加入訂閱")).font(.title2.weight(.semibold)).foregroundStyle(Style.text)
            Text(L("有了訂閱，這裡才會顯示路線、節點和流量。")).font(.subheadline).foregroundStyle(Style.quiet)
            Button(L("新增訂閱"), action: add).buttonStyle(PillStyle())
            Button(L("掃描二維碼"), systemImage: "qrcode.viewfinder", action: scan).buttonStyle(PillStyle(kind: .tinted))
        }
        .padding(20).frame(maxWidth: .infinity, alignment: .leading).card(Radius.widget)
    }
}

struct Tag: View {
    let text: String
    var color = Style.quiet
    var body: some View {
        Text(text).font(.caption2.weight(.medium)).foregroundStyle(color).lineLimit(1)
            .padding(.horizontal, 7).padding(.vertical, 2).background(color.opacity(0.13), in: .capsule)
    }
}

extension Outbound {
    var title: String { switch self { case .proxy: L("代理"); case .direct: L("直連"); case .reject: L("攔截") } }
    var color: Color { switch self { case .proxy: Style.accent; case .direct: Style.good; case .reject: Style.bad } }
}

extension RunMode {
    var title: String { switch self { case .rule: L("規則"); case .global: L("全局"); case .direct: L("直連") } }
}

func copy(_ text: String) { UIPasteboard.general.string = text }

/// "just now" for the first minute, where the system would say "now".
func ago(_ date: Date) -> String { abs(date.timeIntervalSinceNow) < 60 ? L("剛剛") : date.formatted(.relative(presentation: .named)) }
