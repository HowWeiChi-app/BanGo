// 學校生活的資料：行事曆、年級、課表、學習歷程提醒、停課消息。畫面在 SchoolPages.swift。
//
// 行事曆：各校的 PDF 行事曆由人整理成 scraper/data/<學校>/calendar.json（每學期一次，見 docs/calendar.md），
//   App 裡也帶一份（Calendars/），沒網路或 GitHub 上還沒有時用 App 裡的；兩份取 updated 比較新的。
//   每一筆記著是哪幾個年級的事，空的代表全校，只顯示使用者那個年級用得到的。
// 課表、學習歷程自己加的提醒：只存在手機上。
// 停課：直接讀人事行政總處的「天然災害停止上班及上課情形」頁面，只看學校所在的縣市。

import Foundation
import Observation
import UserNotifications

// MARK: - 年級

/// 學年度：8 月開始算新的一年（115 學年度 = 2026 年 8 月到 2027 年 7 月）
nonisolated enum SchoolYear {
    static func current(_ now: Date = .now) -> Int {
        let parts = NoticeDates.taipei.dateComponents([.year, .month], from: now)
        return parts.year! - 1911 - (parts.month! >= 8 ? 0 : 1)
    }
}

/// 使用者幾年級。設定時記下是哪一個學年度設的，過了 8 月自己升一級，不用每年改
@MainActor @Observable
final class GradeSetting {
    static let shared = GradeSetting()
    @ObservationIgnored private let defaults = UserDefaults.standard
    private var base: Int
    private var year: Int

    private init() {
        base = defaults.integer(forKey: "grade")
        year = defaults.integer(forKey: "gradeYear")
    }

    /// 1、2、3；還沒設定是 nil。高三畢業後還是當高三
    var grade: Int? {
        guard (1...3).contains(base) else { return nil }
        // 沒記到是哪一年設的（舊資料）就當作今年設的
        let passed = year == 0 ? 0 : max(0, SchoolYear.current() - year)
        return min(base + passed, 3)
    }

    func set(_ grade: Int?) {
        base = grade ?? 0
        year = SchoolYear.current()
        defaults.set(base, forKey: "grade")
        defaults.set(year, forKey: "gradeYear")
    }

    static func name(_ grade: Int) -> String {
        L(["高一", "高二", "高三"][grade - 1], ["10th grade", "11th grade", "12th grade"][grade - 1])
    }
}

// MARK: - 行事曆

nonisolated struct SchoolEvent: Codable, Hashable, Identifiable, Sendable {
    /// 第一天和最後一天，台灣時間 "yyyy-MM-dd"；只有一天時 end 是 nil
    var date: String
    var end: String?
    var title: String
    /// exam 考試、off 放假、due 截止、event 活動
    var kind: String
    /// 哪幾個年級的事；空的是全校
    var grades: [Int]

    var id: String { "\(date)|\(end ?? "")|\(title)|\(grades)" }
    var last: String { end ?? date }

    func covers(_ day: String) -> Bool { date <= day && day <= last }
    func applies(to grade: Int?) -> Bool { grade == nil || grades.isEmpty || grades.contains(grade!) }

    /// 跟學習歷程有關的截止日（上傳課程學習成果、勾選多元表現、確認修課紀錄這類）
    var isPortfolio: Bool {
        kind == "due" && ["學習成果", "學習歷程", "多元表現", "修課紀錄", "收訖明細"].contains { title.contains($0) }
    }
}

nonisolated struct SchoolCalendarFile: Codable, Sendable {
    var terms: String
    var source: String
    var updated: String
    var events: [SchoolEvent]
}

@MainActor @Observable
final class SchoolCalendarStore {
    private(set) var file: SchoolCalendarFile?
    private(set) var schoolID = ""
    @ObservationIgnored private var fetchedAt: Date?

    /// 換學校或第一次打開：先放 App 裡帶的或上次下載的
    func show(_ school: School) {
        guard school.id != schoolID else { return }
        schoolID = school.id
        fetchedAt = nil
        file = Self.newer(Self.bundled(school), Self.cached(school))
    }

    /// 半天抓一次就夠了：行事曆一學期才改幾次
    func refreshIfStale(_ school: School) async {
        show(school)
        guard school.hasData else { return }
        if let fetchedAt, Date.now.timeIntervalSince(fetchedAt) < 12 * 3600 { return }
        guard let (data, response) = try? await URLSession.shared.data(from: school.calendarURL),
              (response as? HTTPURLResponse)?.statusCode == 200,
              let remote = try? JSONDecoder().decode(SchoolCalendarFile.self, from: data),
              school.id == schoolID else { return }
        fetchedAt = .now
        try? data.write(to: school.calendarCacheURL, options: .atomic)
        file = Self.newer(file, remote)
    }

    func events(for grade: Int?) -> [SchoolEvent] { (file?.events ?? []).filter { $0.applies(to: grade) } }

    /// 放假的日子（全校的 off），找下一個上課日時跳過
    var offDays: Set<String> {
        var days: Set<String> = []
        for event in file?.events ?? [] where event.kind == "off" && event.grades.isEmpty && !event.title.contains("下午") {
            var key = event.date
            while key <= event.last, days.count < 400 {
                days.insert(key)
                guard let date = HomeworkDay.date(key) else { break }
                key = HomeworkDay.key(NoticeDates.taipei.date(byAdding: .day, value: 1, to: date)!)
            }
        }
        return days
    }

    /// 學習歷程頁和提醒用：選了年級才算那個年級的，沒選只算全校的（不拿別的年級的來提醒）
    func portfolioEvents(for grade: Int?) -> [SchoolEvent] {
        (file?.events ?? []).filter { grade == nil ? $0.grades.isEmpty : $0.applies(to: grade) }
    }

    /// 還沒結束的，最近的在前面
    func upcoming(for grade: Int?, from day: String = HomeworkDay.key(.now)) -> [SchoolEvent] {
        events(for: grade).filter { $0.last >= day }
    }

    private static func bundled(_ school: School) -> SchoolCalendarFile? {
        guard let url = Bundle.main.url(forResource: "calendar-\(school.id)", withExtension: "json"),
              let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(SchoolCalendarFile.self, from: data)
    }

    private static func cached(_ school: School) -> SchoolCalendarFile? {
        guard let data = try? Data(contentsOf: school.calendarCacheURL) else { return nil }
        return try? JSONDecoder().decode(SchoolCalendarFile.self, from: data)
    }

    private static func newer(_ a: SchoolCalendarFile?, _ b: SchoolCalendarFile?) -> SchoolCalendarFile? {
        guard let a else { return b }
        guard let b else { return a }
        return b.updated > a.updated ? b : a
    }
}

extension School {
    /// 附中的資料在 scraper/data/ 最上層，其他學校在自己的資料夾
    var calendarURL: URL {
        URL(string: "https://raw.githubusercontent.com/HowWeiChi-app/BanGo/main/scraper/data/")!
            .appending(path: id == "hsnu" ? "calendar.json" : "\(id)/calendar.json")
    }
    var calendarCacheURL: URL { URL.cachesDirectory.appending(path: "calendar-\(id).json") }
    /// 停課消息看哪個縣市（目前支援的學校都在臺北市）；沒有學校就不知道在哪，不查
    var county: String? { hasData ? "臺北市" : nil }
}

// MARK: - 課表

nonisolated struct Timetable: Codable, Equatable, Sendable {
    /// "星期-節"（星期 1 到 5，節 1 開始）→ 科目
    var cells: [String: String] = [:]
    /// 第幾節的上下課時間 "08:10"；沒填就不知道現在第幾節
    var starts: [Int: String] = [:]
    var ends: [Int: String] = [:]
    var periods = 8

    static let days = 1...5

    func subject(_ day: Int, _ period: Int) -> String { cells["\(day)-\(period)"] ?? "" }

    mutating func set(_ day: Int, _ period: Int, _ subject: String) {
        let text = subject.trimmingCharacters(in: .whitespacesAndNewlines)
        cells["\(day)-\(period)"] = text.isEmpty ? nil : text
    }

    var isEmpty: Bool { cells.isEmpty }

    /// 那天有的課，依節次，同一科連堂只算一次
    func subjects(on day: Int) -> [String] {
        var seen: [String] = []
        for period in 1...periods {
            let name = subject(day, period)
            if !name.isEmpty, seen.last != name { seen.append(name) }
        }
        return seen
    }

    /// 星期幾：週一 1 … 週五 5，週末 nil
    static func weekday(of date: Date) -> Int? {
        let value = NoticeDates.taipei.component(.weekday, from: date) - 1
        return days.contains(value) ? value : nil
    }

    /// 下一個有這一科的上課日（從明天開始找兩週，放假的日子跳過），作業預設交這天
    func nextDay(of subject: String, after now: Date = .now, off: Set<String> = []) -> String? {
        let name = subject.trimmingCharacters(in: .whitespaces)
        guard !name.isEmpty else { return nil }
        for offset in 1...14 {
            let date = NoticeDates.taipei.date(byAdding: .day, value: offset, to: now) ?? now
            if !off.contains(HomeworkDay.key(date)), let day = Self.weekday(of: date),
               subjects(on: day).contains(where: { $0.contains(name) || name.contains($0) }) {
                return HomeworkDay.key(date)
            }
        }
        return nil
    }

    /// 現在或下一節課；沒填時間就不知道
    func current(at now: Date = .now) -> (period: Int, subject: String, isNow: Bool)? {
        guard let day = Self.weekday(of: now) else { return nil }
        let parts = NoticeDates.taipei.dateComponents([.hour, .minute], from: now)
        let minute = parts.hour! * 60 + parts.minute!
        for period in 1...periods {
            guard let start = Self.minutes(starts[period]), let end = Self.minutes(ends[period]) else { continue }
            let name = subject(day, period)
            if name.isEmpty || minute >= end { continue }
            return (period, name, minute >= start)
        }
        return nil
    }

    static func minutes(_ text: String?) -> Int? {
        guard let parts = text?.split(separator: ":").compactMap({ Int($0) }), parts.count == 2 else { return nil }
        return parts[0] * 60 + parts[1]
    }
}

@MainActor @Observable
final class TimetableStore {
    private(set) var table = Timetable()
    private static let fileURL = URL.applicationSupportDirectory.appending(path: "timetable.json")

    init() {
        if let data = try? Data(contentsOf: Self.fileURL), let saved = try? JSONDecoder().decode(Timetable.self, from: data) {
            table = saved
        }
    }

    func update(_ change: (inout Timetable) -> Void) {
        var next = table
        change(&next)
        guard next != table else { return }
        table = next
        try? FileManager.default.createDirectory(at: .applicationSupportDirectory, withIntermediateDirectories: true)
        if let data = try? JSONEncoder().encode(table) { try? data.write(to: Self.fileURL, options: .atomic) }
    }
}

// MARK: - 學習歷程

/// 自己加的學習歷程截止日（學校行事曆沒寫到的）
nonisolated struct PortfolioDeadline: Codable, Identifiable, Hashable, Sendable {
    var id = UUID()
    var title: String
    var due: String
}

@MainActor @Observable
final class PortfolioStore {
    private(set) var own: [PortfolioDeadline] = []
    /// 截止前一天晚上 8 點提醒
    private(set) var remind: Bool
    private static let fileURL = URL.applicationSupportDirectory.appending(path: "portfolio.json")
    private static let prefix = "portfolio:"

    init() {
        remind = UserDefaults.standard.bool(forKey: "portfolioRemind")
        if let data = try? Data(contentsOf: Self.fileURL), let saved = try? JSONDecoder().decode([PortfolioDeadline].self, from: data) {
            own = saved
        }
    }

    /// 學校行事曆上的（只看自己年級）加上自己加的，還沒過的，近的在前
    func deadlines(calendar: [SchoolEvent], today: String = HomeworkDay.key(.now)) -> [PortfolioDeadline] {
        let school = calendar.filter(\.isPortfolio).map { PortfolioDeadline(id: Self.stableID($0.id), title: $0.title, due: $0.last) }
        return (school + own).filter { $0.due >= today }.sorted { $0.due < $1.due }
    }

    func isOwn(_ item: PortfolioDeadline) -> Bool { own.contains { $0.id == item.id } }

    func add(_ item: PortfolioDeadline) {
        guard !item.title.trimmingCharacters(in: .whitespaces).isEmpty else { return }
        own.removeAll { $0.id == item.id }
        own.append(item)
        persist()
    }

    func delete(_ item: PortfolioDeadline) {
        own.removeAll { $0.id == item.id }
        persist()
    }

    /// 設定裡的「全部清除」：自己加的截止日和它們排好的提醒都拿掉（學校行事曆上的提醒留著）
    func deleteAll() {
        let ids = own.map { Self.prefix + $0.id.uuidString }
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: ids)
        own = []
        persist()
    }

    /// 打開提醒要先問通知權限；沒給就不打開
    func setRemind(_ on: Bool) async -> Bool {
        if on {
            let granted = (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])) ?? false
            guard granted else { return false }
        }
        remind = on
        UserDefaults.standard.set(on, forKey: "portfolioRemind")
        return true
    }

    /// 重排通知：先清掉這裡排的，再把還沒過的每一件排在前一天 20:00
    func schedule(_ items: [PortfolioDeadline]) async {
        let center = UNUserNotificationCenter.current()
        let pending = await center.pendingNotificationRequests().map(\.identifier).filter { $0.hasPrefix(Self.prefix) }
        center.removePendingNotificationRequests(withIdentifiers: pending)
        guard remind else { return }
        for item in items.prefix(40) {
            guard let due = HomeworkDay.date(item.due),
                  let fire = NoticeDates.taipei.date(byAdding: .hour, value: -4, to: due), fire > .now else { continue }
            let content = UNMutableNotificationContent()
            content.title = L("學習歷程：明天截止", "Portfolio: due tomorrow")
            content.body = item.title
            content.sound = .default
            let parts = NoticeDates.taipei.dateComponents([.year, .month, .day, .hour, .minute], from: fire)
            let request = UNNotificationRequest(identifier: Self.prefix + item.id.uuidString, content: content,
                                                trigger: UNCalendarNotificationTrigger(dateMatching: parts, repeats: false))
            try? await center.add(request)
        }
    }

    private func persist() {
        try? FileManager.default.createDirectory(at: .applicationSupportDirectory, withIntermediateDirectories: true)
        if let data = try? JSONEncoder().encode(own) { try? data.write(to: Self.fileURL, options: .atomic) }
    }

    /// 學校行事曆上的那幾件沒有 UUID，用內容算一個固定的，通知才不會重複
    private static func stableID(_ text: String) -> UUID {
        var hash = [UInt8](repeating: 0, count: 16)
        for (index, byte) in text.utf8.enumerated() { hash[index % 16] = hash[index % 16] &* 31 &+ byte }
        return UUID(uuid: (hash[0], hash[1], hash[2], hash[3], hash[4], hash[5], hash[6], hash[7],
                           hash[8], hash[9], hash[10], hash[11], hash[12], hash[13], hash[14], hash[15]))
    }
}

// MARK: - 停課

nonisolated struct ClosureNews: Equatable, Sendable {
    var county: String
    /// 原文，一行一則，例如「明天停止上班、停止上課。」
    var lines: [String]
    /// 總處頁面上寫的更新時間
    var updated: Date

    /// 把「今天」「明天」換成真正的日期（從總處更新的那天算），已經過去的那天不留。
    /// 晚上 9 點發的「明天停課」，半夜打開時才不會被看成後天
    func lines(now: Date = .now) -> [String] {
        let calendar = NoticeDates.taipei
        let base = calendar.startOfDay(for: updated)
        let today = calendar.startOfDay(for: now)
        return lines.compactMap { line in
            let offset = line.contains("明天") ? 1 : 0
            guard let day = calendar.date(byAdding: .day, value: offset, to: base), day >= today else { return nil }
            let parts = calendar.dateComponents([.month, .day, .weekday], from: day)
            let name = "\(parts.month!)/\(parts.day!)（週\(["日", "一", "二", "三", "四", "五", "六"][parts.weekday! - 1])）"
            let label = day == today ? "今天 \(name)" : (calendar.date(byAdding: .day, value: 1, to: today) == day ? "明天 \(name)" : name)
            return line.replacing(offset == 1 ? "明天" : "今天", with: label)
        }
    }
}

nonisolated enum ClosureParser {
    static let pageURL = URL(string: "https://www.dgpa.gov.tw/typh/daily/nds.html")!

    /// 讀不懂（不是那個頁面）回 nil；讀得懂但這個縣市沒有消息，回 lines 空的
    static func parse(_ html: String, county: String) -> ClosureNews? {
        guard let stamp = html.firstMatch(of: /更新時間：\s*(\d{4})\/(\d{1,2})\/(\d{1,2})\s+(\d{1,2}):(\d{2})/),
              let updated = NoticeDates.taipei.date(from: DateComponents(year: Int(stamp.1), month: Int(stamp.2), day: Int(stamp.3),
                                                                          hour: Int(stamp.4), minute: Int(stamp.5)))
        else { return nil }
        var lines: [String] = []
        for row in html.matches(of: /headers='city_Name'[^>]*>(.*?)<\/TD>\s*<TD headers='StopWorkSchool_Info'[^>]*>(.*?)<\/TD>/.dotMatchesNewlines()) {
            guard plain(String(row.1)) == county else { continue }
            lines = String(row.2).split(separator: /<br\s*\/?>/.ignoresCase()).map { plain(String($0)) }.filter { !$0.isEmpty }
        }
        return ClosureNews(county: county, lines: lines, updated: updated)
    }

    private static func plain(_ html: String) -> String {
        html.replacing(/<[^>]+>/, with: "").replacing("&nbsp;", with: " ").trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

@MainActor @Observable
final class ClosureStore {
    /// 有停課（或照常上課）的消息才有值
    private(set) var news: ClosureNews?
    /// 上一次沒讀到；有舊消息時畫面上會註明是幾點的資料
    private(set) var failed = false
    @ObservationIgnored private var fetchedAt: Date?

    func refresh(county: String?, force: Bool = false) async {
        guard let county else {
            // 沒有學校：不猜縣市，上一間學校的消息也清掉
            news = nil
            failed = false
            fetchedAt = nil
            return
        }
        if !force, let fetchedAt, Date.now.timeIntervalSince(fetchedAt) < 10 * 60 { return }
        var request = URLRequest(url: ClosureParser.pageURL, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 15)
        request.setValue("text/html", forHTTPHeaderField: "Accept")
        guard let (data, response) = try? await URLSession.shared.data(for: request),
              (response as? HTTPURLResponse)?.statusCode == 200,
              let html = String(data: data, encoding: .utf8),
              let parsed = ClosureParser.parse(html, county: county) else {
            failed = true
            dropStale()
            return
        }
        guard county == AppSettings.shared.school.county else { return }  // 下載途中換了學校
        failed = false
        fetchedAt = .now
        news = parsed.lines.isEmpty || Date.now.timeIntervalSince(parsed.updated) > 36 * 3600 ? nil : parsed
    }

    /// 讀不到新的時，舊消息超過一天半就不再顯示，免得昨天的「明天停課」被當成今天的
    private func dropStale() {
        if let news, Date.now.timeIntervalSince(news.updated) > 36 * 3600 { self.news = nil }
    }
}
