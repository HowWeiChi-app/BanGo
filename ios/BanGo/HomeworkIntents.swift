// 捷徑動作「從通知記作業」：把一段文字（例如 Classroom 通知的標題和內容）記成作業。
// 學校不讓第三方 App 用學校帳號登入 Google，校板讀不到 Classroom；但 iOS 27 的捷徑可以設定
// 「收到 Classroom 的通知時」自動執行，把通知內容交給這個動作。不用登入，也不上傳。
// 通知裡讀不到日期就先放明天，作業上會寫「從通知記的，日期要確認」。

import AppIntents
import Foundation

struct AddHomeworkFromText: AppIntent {
    static let title: LocalizedStringResource = "從通知記作業"
    static let description = IntentDescription("把「新作業：…」這種通知記成校板的作業；公告、留言、發還、成績的通知不會記。讀不到日期就先放明天，打開校板確認一下。")
    static let openAppWhenRun = false

    @Parameter(title: "通知內容")
    var text: String

    static var parameterSummary: some ParameterSummary { Summary("把 \(\.$text) 記成作業") }

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        guard let item = HomeworkNotice.homework(from: text) else {
            return .result(dialog: "這段文字裡沒有找到作業")
        }
        let added = HomeworkStore.shared.addIfNew(item)
        return .result(dialog: added ? "記下了：\(item.title)" : "這份作業已經記過了")
    }
}

struct BanGoShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: AddHomeworkFromText(), phrases: ["用\(.applicationName)記作業"],
                    shortTitle: "從通知記作業", systemImageName: "plus.circle")
    }
}

/// 從通知文字找出作業：「XX 發布了新作業：習作 2-1」這種，冒號後面是作業名稱；日期、科目用拍黑板的同一套規則
nonisolated enum HomeworkNotice {
    private static let appNames: Set<String> = ["classroom", "google classroom", "校板", "bango"]
    /// 一定要有「新作業：」這種標記，才算是派了作業；公告、留言、教材、發還、成績的通知都不要
    private static let marker = #"(?:新作業|新的作業|作業|新測驗|測驗|新問題|assignment|quiz|question)\s*[：:]\s*(.+)$"#
    private static let strongMarkers = ["新作業", "新的作業", "新測驗", "new assignment"]
    private static let notHomework = ["發還", "退回", "評分", "成績", "留言", "回覆", "提及", "教材", "公告", "已繳交", "已交",
                                      "returned", "graded", "comment", "replied", "mentioned", "material", "announcement", "turned in"]

    static func homework(from text: String, now: Date = .now) -> Homework? {
        let lines = text.components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty && !appNames.contains($0.lowercased()) }
        guard !lines.isEmpty else { return nil }
        // 有「新作業：」的那行，冒號後面就是作業名稱；沒有這種標記就不記
        var name: String?
        var strong = false
        for line in lines {
            if let range = line.range(of: marker, options: [.regularExpression, .caseInsensitive]) {
                let found = String(line[range])
                if let colon = found.firstIndex(where: { $0 == "：" || $0 == ":" }) {
                    name = String(found[found.index(after: colon)...]).trimmingCharacters(in: .whitespaces)
                    strong = strongMarkers.contains { found.localizedCaseInsensitiveContains($0) } && !notHomework.contains { line[..<range.lowerBound].localizedCaseInsensitiveContains($0) }
                    break
                }
            }
        }
        // 只寫「作業：」的（例如「已發還作業：…」「在作業：… 留言」），整段沒有發還、留言這類字才算；
        // 寫了「新作業：」的就是派作業，作業名稱叫「成績檢討」也照記
        if !strong, notHomework.contains(where: { text.localizedCaseInsensitiveContains($0) }) { return nil }
        guard let name, var draft = BoardReader.drafts(from: [name], now: now).first else { return nil }
        // 名稱那行沒寫日期，看看通知其他行有沒有（例如「截止日期：12月30日」）
        if draft.guessed {
            let rest = lines.filter { $0 != name }.joined(separator: " ")
            let mentions = NoticeDates.find(title: "", content: rest, posted: now)
            if let mention = mentions.first(where: { $0.kind == .deadline }) ?? mentions.last,
               HomeworkDay.offset(HomeworkDay.key(mention.date), now: now) >= 0 {
                draft.due = HomeworkDay.key(mention.date)
                draft.guessed = false
            }
        }
        if draft.subject.isEmpty, let subject = BoardReader.subject(in: lines.joined(separator: " ")) { draft.subject = subject }
        return Homework(title: draft.title, subject: draft.subject, due: draft.due,
                        note: draft.guessed ? "從通知記的，沒寫日期，先放明天" : "從通知記的，日期要確認")
    }
}
