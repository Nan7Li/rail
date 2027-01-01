/// Guesses what a group is for from its name.
enum GroupLook {
    private static let regions = ["香港", "台灣", "台湾", "日本", "新加坡", "美國", "美国", "韓國", "韩国", "英國", "英国", "德國", "德国", "法國", "法国", "hong kong", "taiwan", "japan", "singapore", "united states", "korea", "germany"]
    private static let codes: Set<String> = ["hk", "tw", "jp", "sg", "us", "kr", "uk", "de", "fr"]
    static func isRegion(_ name: String) -> Bool {
        let name = name.lowercased()
        return regions.contains { name.contains($0) } || name.split { !$0.isLetter }.contains { codes.contains(String($0)) }
    }

    private static let symbols: [([String], String)] = [
        (["ai", "gpt", "claude", "openai", "gemini"], "sparkles"), (["影音", "媒體", "媒体", "netflix", "youtube", "stream", "disney"], "play.fill"),
        (["telegram", "訊息", "消息"], "paperplane.fill"), (["apple", "蘋果", "苹果"], "apple.logo"), (["game", "遊戲", "游戏", "steam"], "gamecontroller.fill"),
        (["廣告", "广告", "攔截", "拦截", "reject", "ads"], "hand.raised.fill"), (["直連", "直连", "direct"], "arrow.right"),
        (["自動", "自动", "auto"], "wand.and.stars"), (["google", "搜尋"], "magnifyingglass"), (["github", "開發", "开发"], "chevron.left.forwardslash.chevron.right"),
    ]
    static func symbol(_ name: String) -> String {
        if isRegion(name) { return "mappin" }
        let lower = name.lowercased(), words = Set(lower.split { !($0.isLetter && $0.isASCII) }.map(String.init))
        // "ai" must be a word of its own, or "Taiwan" would match.
        return symbols.first { keys, _ in keys.contains { $0.count > 2 || !$0.allSatisfy(\.isASCII) ? lower.contains($0) : words.contains($0) } }?.1 ?? "point.topleft.down.to.point.bottomright.curvepath"
    }
}
