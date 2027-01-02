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
