// 從公告內文找出日期。代理人（NoticeAgent.swift）排待辦用的日期全部來自這裡，不讓模型自己寫日期：
// 模型只能從這裡找到的候選裡挑，每個日期都對得回公告的原句。
// 看得懂：115年12月7日、2026/12/7、12/7(一)、12月7日17:00、下午5時、自A起至B止；沒寫年份的用公告日期推。

import Foundation

nonisolated struct DateMention: Hashable, Sendable {
    enum Kind: String, Codable, Sendable {
        case deadline   // 截止日：「至 12/20 止」「12/20 前」
        case event      // 活動、考試當天；好幾天的活動是第一天
        case other      // 不用排進待辦的：開始報名的那天、活動的最後一天
    }

    let date: Date
    let hasTime: Bool
    let kind: Kind
    /// 公告裡寫到這個日期的那一句
    let quote: String
}

nonisolated enum NoticeDates {
    static let taipei: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Taipei")!
        return calendar
    }()

    // 年（可省略）、月、日、星期（可省略）、時間（可省略）
    private static let pattern = try! NSRegularExpression(pattern:
        #"(?<![\d/.])(?:(?:中華)?(?:民國)?\s*(\d{2,4})\s*(?:年|[/.\-])\s*)?(?<!\d)(\d{1,2})\s*(月|[/.\-])\s*(\d{1,2})(?![\d/])\s*日?"#
        + #"\s*(?:[(（]\s*(?:星期|週|周)?[一二三四五六日天]\s*[)）])?"#
        + #"\s*(?:(上午|下午|中午|晚上|晚間|凌晨)?\s*(\d{1,2})\s*(?:[:：]\s*(\d{2})|[時點]\s*(?:(\d{1,2})\s*分|(半))?))?"#)
    private static let link = try! NSRegularExpression(pattern: #"(?:https?://|www\.)[^\s<>"，。；、）)]+"#)

    /// 找出標題和內文裡的日期。posted 是公告日期，用來推沒寫的年份
    static func find(title: String, content: String, posted: Date) -> [DateMention] {
        var result: [DateMention] = []
        var seen = Set<String>()
        for sentence in ([title] + sentences(content)) {
            for mention in find(in: sentence, posted: posted) {
                // 同一天同一種只留第一次出現的
                if seen.insert("\(mention.kind.rawValue)-\(mention.date.timeIntervalSince1970)").inserted { result.append(mention) }
            }
        }
        return result
    }

    private static func sentences(_ text: String) -> [String] {
        text.split { "。；;\n".contains($0) }
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
    }

    private static func find(in sentence: String, posted: Date) -> [DateMention] {
        // 網址裡的數字不是日期：換成一樣長的空白，位置才不會跑掉
        let masked = NSMutableString(string: sentence)
        for match in link.matches(in: sentence, range: NSRange(location: 0, length: masked.length)).reversed() {
            masked.replaceCharacters(in: match.range, with: String(repeating: " ", count: match.range.length))
        }
        let text = masked as NSString

        return pattern.matches(in: text as String, range: NSRange(location: 0, length: text.length)).compactMap { match in
            func group(_ i: Int) -> String? {
                match.range(at: i).location == NSNotFound ? nil : text.substring(with: match.range(at: i))
            }
            let year = group(1).flatMap { Int($0) }
            guard let month = group(2).flatMap({ Int($0) }), let day = group(4).flatMap({ Int($0) }),
                  (1...12).contains(month), (1...31).contains(day) else { return nil }
            // 「12-7」「3.5」沒有年份的話多半不是日期
            if year == nil, let separator = group(3), separator == "-" || separator == "." { return nil }

            let before = text.substring(to: match.range.location)
            let after = text.substring(from: match.range.location + match.range.length)
            // 「1/3 名額」是分數；「02-12/34」這種電話的後半也不是
            if group(3) == "/", ["名", "以上", "以下", "的"].contains(where: after.trimmingCharacters(in: .whitespaces).hasPrefix) { return nil }

            var hour = group(6).flatMap { Int($0) }
            var minute = group(7).flatMap { Int($0) } ?? group(8).flatMap { Int($0) } ?? (group(9) == nil ? 0 : 30)
            if let h = hour, let half = group(5), ["下午", "晚上", "晚間"].contains(half), h < 12 { hour = h + 12 }
            if hour == 24 { hour = 23; minute = 59 }  // 「12/20 24:00」是那天的最後一刻
            if let h = hour, h > 23 || minute > 59 { hour = nil }

            guard let date = resolve(year: year, month: month, day: day, hour: hour, minute: hour == nil ? 0 : minute, posted: posted)
            else { return nil }
            return DateMention(date: date, hasTime: hour != nil, kind: kind(before: before, after: after),
                               quote: clip(sentence, around: match.range))
        }
    }

    /// 兩、三位數是民國年。沒寫年份：挑離公告日期最近、又不會太早的那一年
    private static func resolve(year: Int?, month: Int, day: Int, hour: Int?, minute: Int, posted: Date) -> Date? {
        func make(_ year: Int) -> Date? {
            let parts = DateComponents(year: year, month: month, day: day, hour: hour ?? 0, minute: minute)
            guard let date = taipei.date(from: parts), taipei.component(.day, from: date) == day else { return nil }  // 2/30 不算
            return date
        }
        if let year {
            let full = year < 1000 ? year + 1911 : year
            return (2000...2100).contains(full) ? make(full) : nil
        }
        let base = taipei.component(.year, from: posted)
        let earliest = posted.addingTimeInterval(-90 * 86400)
        return [base, base + 1].compactMap(make).first { $0 >= earliest }
    }

    private static func kind(before: String, after: String) -> DateMention.Kind {
        let tail = String(before.suffix(8)), head = String(after.prefix(8)).trimmingCharacters(in: .whitespaces)
        // 「14:00-16:00」後面接的是時間，不是另一個日期
        let isTimeRange = head.range(of: #"^[-~～–—至到]\s*\d{1,2}\s*[:：時點]"#, options: .regularExpression) != nil
        // 只看緊接在後面的字：「12/7 起至 12/20 止」的第一個是開始
        // 「12/23 前於官網公告」「錄取公告：12/23」是主辦單位的事
        if tail.contains("公告") || String(after.prefix(14)).contains("公告") { return .other }
        let isSignup = ["報名", "申請", "繳", "登記", "收件", "填", "投稿", "徵", "受理", "選課", "選填", "登錄"].contains(where: before.contains)
        if head.hasPrefix("起") || head.hasPrefix("開始") { return isSignup || head.contains("報名") ? .other : .event }
        // 「考試自 1/8 起至 1/11 止」：前面有開始那天、又不是報名繳交，最後一天不是截止日
        let endsRange = before.range(of: #"\d\s*[月/].*[至到~～\-–—]\s*$"#, options: .regularExpression) != nil
        if endsRange, !isSignup { return .other }
        if ["前", "止", "截止", "以前", "之前", "放學前", "上課前", "下班前", "為止", "結束", "內"].contains(where: head.hasPrefix) { return .deadline }
        if !isTimeRange, ["至", "到", "~", "～", "-", "–", "—"].contains(where: head.hasPrefix) { return isSignup ? .other : .event }
        if ["截止", "期限", "最遲", "逾期", "於即日起至", "即日起至"].contains(where: tail.contains) { return .deadline }
        // 起訖的後半：報名、申請、繳交這種是截止日；活動的最後一天不用排
        if let last = tail.trimmingCharacters(in: .whitespaces).last, "至到~～-–—".contains(last) {
            return isSignup ? .deadline : .other
        }
        return .event
    }

    /// 原句太長就只留日期附近
    private static func clip(_ sentence: String, around range: NSRange, limit: Int = 70) -> String {
        let text = sentence as NSString
        guard text.length > limit else { return sentence }
        let start = max(0, min(range.location - (limit - range.length) / 2, text.length - limit))
        let safe = text.rangeOfComposedCharacterSequences(for: NSRange(location: start, length: limit))
        return (start > 0 ? "…" : "") + text.substring(with: safe) + (start + limit < text.length ? "…" : "")
    }
}
