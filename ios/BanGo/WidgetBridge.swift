// 把桌面小工具要顯示的東西寫成 widget.json，放在跟小工具共用的 App Group 資料夾。
// 小工具（BanGoWidget/）不能讀 App 自己的檔案，所以作業、課表、行事曆有變動就重寫一份，再請系統重畫小工具。
// 格式改了兩邊（這裡和 BanGoWidget/WidgetData.swift）要一起改。

import Foundation
import WidgetKit

nonisolated struct WidgetSnapshot: Codable, Equatable, Sendable {
    struct Work: Codable, Equatable, Sendable { var title: String; var subject: String; var due: String }
    struct Event: Codable, Equatable, Sendable { var date: String; var end: String?; var title: String; var kind: String }

    /// 星期 "1"…"5" → 每一節的科目，空堂是 ""
    var days: [String: [String]] = [:]
    /// 第 1 節開始的上下課時間 "08:10"，沒填是 ""
    var starts: [String] = []
    var ends: [String] = []
    var homework: [Work] = []
    var events: [Event] = []
    var off: [String] = []

    static let group = "group.io.github.howweichi.bango"
    static var fileURL: URL? {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group)?.appending(path: "widget.json")
    }
}

@MainActor
enum WidgetBridge {
    private static var last: WidgetSnapshot?

    static func update(homework: [Homework], timetable: Timetable, calendar: SchoolCalendarStore, grade: Int?) {
        var snap = WidgetSnapshot()
        for day in Timetable.days {
            snap.days["\(day)"] = (1...timetable.periods).map { timetable.subject(day, $0) }
        }
        snap.starts = (1...timetable.periods).map { timetable.starts[$0] ?? "" }
        snap.ends = (1...timetable.periods).map { timetable.ends[$0] ?? "" }
        snap.homework = homework.prefix(20).map { .init(title: $0.title, subject: $0.subject, due: $0.due) }
        // 沒選年級時只放全校的，免得小工具上出現別的年級的考試
        let events = grade == nil ? calendar.upcoming(for: nil).filter(\.grades.isEmpty) : calendar.upcoming(for: grade)
        snap.events = events.prefix(20).map { .init(date: $0.date, end: $0.end, title: $0.title, kind: $0.kind) }
        snap.off = calendar.offDays.filter { $0 >= HomeworkDay.key(.now) }.sorted()
        guard snap != last, let url = WidgetSnapshot.fileURL, let data = try? JSONEncoder().encode(snap) else { return }
        try? data.write(to: url, options: .atomic)
        last = snap
        WidgetCenter.shared.reloadAllTimelines()
    }

    /// 只換作業那一段：捷徑在背景記了作業、按了完成或刪除時（App 畫面不一定在），小工具也要跟著變
    static func updateHomework(_ open: [Homework]) {
        guard let url = WidgetSnapshot.fileURL else { return }
        var snap = (try? Data(contentsOf: url)).flatMap { try? JSONDecoder().decode(WidgetSnapshot.self, from: $0) } ?? WidgetSnapshot()
        let works = open.prefix(20).map { WidgetSnapshot.Work(title: $0.title, subject: $0.subject, due: $0.due) }
        guard snap.homework != works, let data = try? JSONEncoder().encode({ snap.homework = works; return snap }()) else { return }
        try? data.write(to: url, options: .atomic)
        last = snap
        WidgetCenter.shared.reloadAllTimelines()
    }
}
