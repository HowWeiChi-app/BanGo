// 讀 App 寫的 widget.json（格式跟 BanGo/WidgetBridge.swift 的 WidgetSnapshot 一樣），算出某個時間點要顯示什麼。

import Foundation

struct WidgetSnapshot: Codable {
    struct Work: Codable { var title: String; var subject: String; var due: String }
    struct Event: Codable { var date: String; var end: String?; var title: String; var kind: String }
    var days: [String: [String]] = [:]
    var starts: [String] = []
    var ends: [String] = []
    var homework: [Work] = []
    var events: [Event] = []
    var off: [String] = []

    static func load() -> WidgetSnapshot? {
        guard let url = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: "group.io.github.howweichi.bango")?
                .appending(path: "widget.json"),
              let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(WidgetSnapshot.self, from: data)
    }
}

enum Taipei {
    static let calendar: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "Asia/Taipei")!
        c.locale = Locale(identifier: "zh_Hant_TW")
        return c
    }()

    static func key(_ date: Date) -> String {
        let p = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", p.year!, p.month!, p.day!)
    }

    static func date(_ key: String) -> Date? {
        let n = key.split(separator: "-").compactMap { Int($0) }
        guard n.count == 3 else { return nil }
        return calendar.date(from: DateComponents(year: n[0], month: n[1], day: n[2]))
    }

    static func offset(_ key: String, from now: Date) -> Int {
        guard let d = date(key) else { return 0 }
        return calendar.dateComponents([.day], from: calendar.startOfDay(for: now), to: d).day ?? 0
    }

    static func minutes(_ text: String) -> Int? {
        let p = text.split(separator: ":").compactMap { Int($0) }
        return p.count == 2 ? p[0] * 60 + p[1] : nil
    }

    static func short(_ key: String) -> String {
        guard let d = date(key) else { return key }
        let p = calendar.dateComponents([.month, .day], from: d)
        return "\(p.month!)/\(p.day!)"
    }

    static func weekdayName(_ day: Int) -> String { "週" + ["一", "二", "三", "四", "五"][day - 1] }
}

/// 某個時間點小工具上要寫的東西
struct WidgetDay {
    /// 「現在第 3 節」「下一節 10:10」「明天」「週一」
    var label = ""
    /// 那天的課（連堂只算一次），或現在／下一節那一科放第一個
    var classes: [String] = []
    var highlight: String?
    var homework: [(title: String, when: String, urgent: Bool)] = []
    var event: String?

    init() {}

    init(_ snap: WidgetSnapshot, at now: Date) {
        let cal = Taipei.calendar
        let today = Taipei.key(now)
        let weekday = cal.component(.weekday, from: now) - 1
        let minute = cal.component(.hour, from: now) * 60 + cal.component(.minute, from: now)
        let off = Set(snap.off)

        // 今天上課、時間填了：現在或下一節
        if (1...5).contains(weekday), !off.contains(today), let periods = snap.days["\(weekday)"] {
            for (i, name) in periods.enumerated() where !name.isEmpty {
                guard i < snap.starts.count, let start = Taipei.minutes(snap.starts[i]), let end = Taipei.minutes(snap.ends[i]),
                      minute < end else { continue }
                label = minute >= start ? "現在第 \(i + 1) 節" : "下一節 \(snap.starts[i])"
                highlight = name
                classes = unique(periods.dropFirst(i + 1))
                break
            }
        }
        // 沒有下一節：下一個上課日（下午 4 點以後、週末、放假）
        if highlight == nil {
            let startOffset = (cal.component(.hour, from: now) >= 16 || !(1...5).contains(weekday) || off.contains(today)) ? 1 : 0
            for add in startOffset...(startOffset + 14) {
                let date = cal.date(byAdding: .day, value: add, to: now)!
                let d = cal.component(.weekday, from: date) - 1
                guard (1...5).contains(d), !off.contains(Taipei.key(date)), let periods = snap.days["\(d)"] else { continue }
                label = add == 0 ? "今天" : add == 1 ? "明天" : add < 7 ? Taipei.weekdayName(d) : Taipei.short(Taipei.key(date))
                classes = unique(periods[...])
                break
            }
        }

        homework = snap.homework.prefix(3).map { work in
            let left = Taipei.offset(work.due, from: now)
            let when = left < 0 ? "過期 \(-left) 天" : left == 0 ? "今天交" : left == 1 ? "明天交" : "\(Taipei.short(work.due)) 交"
            return (work.subject.isEmpty ? work.title : "\(work.subject) \(work.title)", when, left <= 1)
        }
        if let next = snap.events.first(where: { ($0.end ?? $0.date) >= today }) {
            let left = Taipei.offset(next.date, from: now)
            let when = left <= 0 ? "今天" : left == 1 ? "明天" : "\(left) 天後"
            event = "\(Taipei.short(next.date)) \(next.title)（\(when)）"
        }
    }

    private func unique(_ names: ArraySlice<String>) -> [String] {
        var out: [String] = []
        for n in names where !n.isEmpty && out.last != n { out.append(n) }
        return out
    }
}
