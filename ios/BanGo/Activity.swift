// 每天完成了幾項（作業按完成、讀書計畫打勾），給「我的」算連續天數、畫日曆用。
// 另外存一份：完成的作業 30 天後會清掉，讀書計畫重排或刪掉也會不見，紀錄不能跟著消失。
// 更新前的資料：作業有記完成時間的補進來；讀書計畫以前沒記哪天打勾，不猜。

import Foundation

@MainActor @Observable
final class ActivityLog {
    static let shared = ActivityLog()

    /// "yyyy-MM-dd"（台灣時間）→ 那天完成幾項
    private(set) var days: [String: Int] = [:]
    private static let fileURL = URL.applicationSupportDirectory.appending(path: "activity.json")

    private init() {
        if let data = try? Data(contentsOf: Self.fileURL), let saved = try? JSONDecoder().decode([String: Int].self, from: data) {
            days = saved
        } else if !FileManager.default.fileExists(atPath: Self.fileURL.path),
                  let data = try? Data(contentsOf: URL.applicationSupportDirectory.appending(path: "homework.json")),
                  let homework = try? JSONDecoder().decode([Homework].self, from: data) {
            // 第一次：之前按完成的作業有記到哪天（doneAt，留 30 天），補進來，更新後不會從 0 開始
            for at in homework.filter(\.done).compactMap(\.doneAt) { days[HomeworkDay.key(at), default: 0] += 1 }
            save()
        }
    }

    /// 完成一項加一，取消完成減一（減在當初完成的那天）
    func add(_ day: String, _ change: Int) {
        let next = max(0, (days[day] ?? 0) + change)
        days[day] = next == 0 ? nil : next
        save()
    }

    func count(on day: String) -> Int { days[day] ?? 0 }

    var total: Int { days.values.reduce(0, +) }

    /// 連續幾天有完成東西。今天還沒做不算中斷，從昨天往回算
    func streak(today: String = HomeworkDay.key(.now)) -> Int {
        let start = HomeworkDay.date(today) ?? .now
        var offset = count(on: today) > 0 ? 0 : -1
        var n = 0
        while count(on: HomeworkDay.adding(offset, to: start)) > 0, n < 3650 {
            n += 1
            offset -= 1
        }
        return n
    }

    func clear() {
        days = [:]
        save()  // 存空的，不刪檔：刪掉的話下次打開又會從作業補回來
    }

    private func save() {
        try? FileManager.default.createDirectory(at: .applicationSupportDirectory, withIntermediateDirectories: true)
        try? JSONEncoder().encode(days).write(to: Self.fileURL, options: .atomic)
    }
}
