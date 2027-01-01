// 公告代理人的核心：把公告變成待辦，和用公告回答問題。全部在手機上跑（Apple Intelligence 的裝置端模型），
// 公告和問題都不會傳出去。分工：
//   - 日期由程式從原文抓（NoticeDates），模型只能從候選裡挑一個號碼，不能自己寫日期
//   - 模型判斷「這件事高中生要不要做」「怎麼寫成一句待辦」
//   - 回答問題時，模型用工具搜尋、閱讀公告；附上的來源一定是它真的讀過的
// 手機沒有 Apple Intelligence 時改用規則：待辦用公告標題，問問題變成搜尋。

import Foundation
import FoundationModels

/// 代理人從一則公告整理出來的一件事
nonisolated struct AgentTask: Codable, Hashable, Identifiable, Sendable {
    let noticeID: String
    let title: String
    let date: Date
    let hasTime: Bool
    let isDeadline: Bool
    /// 公告裡寫到這個日期的原句（Classroom 的作業是說明的第一行）
    let quote: String
    /// 不是公告來的（Classroom 的作業）才有：打開的網址、哪一門課。用 var 加預設值，舊的 agent.json 才讀得回來
    var link: URL? = nil
    var source: String? = nil

    var id: String { "\(noticeID)|\(date.timeIntervalSince1970)|\(isDeadline)" }

    /// 過期了沒：沒寫時間的算到那天結束
    func isOver(_ now: Date = .now) -> Bool {
        hasTime ? date < now : NoticeDates.taipei.startOfDay(for: date) < NoticeDates.taipei.startOfDay(for: now)
    }
}

nonisolated enum NoticeAgent {
    /// 模型能不能用；不能用時是原因
    enum Status: Equatable { case ready, preparing, turnedOff, unsupported }

    static var status: Status {
        switch SystemLanguageModel.default.availability {
        case .available: SystemLanguageModel.default.supportsLocale(Locale(identifier: "zh_TW")) ? .ready : .unsupported
        case .unavailable(.modelNotReady): .preparing
        case .unavailable(.appleIntelligenceNotEnabled): .turnedOff
        case .unavailable: .unsupported
        }
    }

    // MARK: - 公告 → 待辦

    @Generable
    struct Draft {
        @Guide(description: "這則公告裡，在校高中生自己需要報名、繳交、參加或準備的事。沒有就給空的")
        var tasks: [Item]

        @Generable
        struct Item {
            @Guide(description: "這件事用的日期是第幾號候選")
            var dateNumber: Int
            @Guide(description: "一句待辦，動詞開頭，12 個字左右，繁體中文，不要寫日期。例：報名科學營、繳交獎學金申請表")
            var action: String
        }
    }

    private static let taskInstructions = """
        你是高中生的公告助理，從學校公告整理出學生自己要做的事。
        只根據公告內容，不要猜。日期只能從候選清單選號碼。
        以下不是待辦，不要列：成績或名單公布、主辦單位要做的事、給老師或國中生或畢業生的事、學校內部作業、公文日期、純粹的說明。
        有報名或繳交截止日就選截止日；要到場參加的活動或考試選活動當天。同一件事只列一次，最多 3 件。
        """

    /// 整理一則公告。沒有還沒到的日期就直接回空的，不用問模型
    @concurrent
    static func tasks(for notice: Notice, now: Date = .now) async throws -> [AgentTask] {
        let candidates = candidates(for: notice, now: now)
        guard !candidates.isEmpty else { return [] }
        guard status == .ready else { return ruleTasks(notice, candidates) }

        let list = candidates.enumerated().map { index, mention in
            "\(index + 1). \(mention.kind == .deadline ? "截止" : "當天") \(day(mention.date))：「\(mention.quote)」"
        }.joined(separator: "\n")
        let prompt = """
            公告標題：\(notice.title)
            公告內容：\(notice.content.prefix(900))

            日期候選：
            \(list)
            """
        let session = LanguageModelSession(instructions: taskInstructions)
        do {
            let draft = try await session.respond(to: prompt, generating: Draft.self,
                                                  options: GenerationOptions(sampling: .greedy, maximumResponseTokens: 400)).content
            var used = Set<Int>()
            return draft.tasks.prefix(3).compactMap { item in
                let index = item.dateNumber - 1
                let title = item.action.trimmingCharacters(in: .whitespacesAndNewlines)
                // 號碼不在清單裡、重複、沒寫內容的都不要
                guard candidates.indices.contains(index), !title.isEmpty, used.insert(index).inserted else { return nil }
                return checked(title, candidates[index]).map { task(notice, candidates[index], title: $0) }
            }
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            // 內容太長、被安全機制擋下：這一則改用規則，不要整批停掉
            return ruleTasks(notice, candidates)
        }
    }

    /// 模型偶爾會把「報名」配到活動當天，照著做會錯過報名：原句沒提到報名就改成「參加」，沒提到繳交的就不要
    private static func checked(_ title: String, _ mention: DateMention) -> String? {
        let short = String(title.prefix(30))
        guard mention.kind == .event else { return short }
        if short.contains("繳"), !mention.quote.contains("繳") { return nil }
        guard mention.quote.range(of: "報名(日期|時間|日|截止)", options: .regularExpression) == nil,
              let signup = short.range(of: "^(線上|網路|上網)?報名(參加)?", options: .regularExpression) else { return short }
        let rest = short[signup.upperBound...]
        return rest.isEmpty ? nil : "參加\(rest)"
    }

    /// 還沒到的截止日和活動日，最多 6 個
    static func candidates(for notice: Notice, now: Date = .now) -> [DateMention] {
        NoticeDates.find(title: notice.title, content: notice.content, posted: notice.postedAt ?? now)
            // 「請貴校於…前」是寫給學校的，不是學生的事
            .filter { $0.kind != .other && !$0.quote.contains("貴校") && !task(notice, $0, title: "").isOver(now) }
            .prefix(6).map { $0 }
    }

    /// 沒有模型時：有截止日就用第一個截止日，不然用第一個活動日，待辦寫公告標題
    private static func ruleTasks(_ notice: Notice, _ candidates: [DateMention]) -> [AgentTask] {
        (candidates.first { $0.kind == .deadline } ?? candidates.first).map { [task(notice, $0, title: notice.title)] } ?? []
    }

    private static func task(_ notice: Notice, _ mention: DateMention, title: String) -> AgentTask {
        AgentTask(noticeID: notice.id, title: title, date: mention.date, hasTime: mention.hasTime,
                  isDeadline: mention.kind == .deadline, quote: mention.quote)
    }

    static func day(_ date: Date) -> String {
        let parts = NoticeDates.taipei.dateComponents([.year, .month, .day, .weekday], from: date)
        return "\(parts.year!)/\(parts.month!)/\(parts.day!)（\(["日", "一", "二", "三", "四", "五", "六"][parts.weekday! - 1])）"
    }

    // MARK: - 問公告

    /// 代理人做了哪一步，畫面上會一步一步列出來
    enum Step: Hashable, Sendable {
        case search(String, found: Int)
        case read(String)
    }

    struct Answer: Sendable {
        let text: String
        let sources: [Notice]
        /// 答案寫了公告裡沒有的日期：畫面上要提醒看原文
        var hasUnknownDate = false
    }

    @Generable
    struct Reply {
        @Guide(description: "公告內容裡有沒有這個問題的答案")
        var found: Bool
        @Guide(description: "用繁體中文回答，三句以內。公告裡沒有就說公告裡沒有寫")
        var answer: String
        @Guide(description: "回答根據的公告編號；沒有就給空的")
        var noticeNumbers: [Int]
    }

    @concurrent
    static func ask(_ question: String, notices: [Notice], now: Date = .now,
                    onStep: @escaping @Sendable (Step) -> Void) async throws -> Answer {
        let desk = Desk(notices: notices, onStep: onStep)
        guard status == .ready else {
            // 沒有模型：把問題當關鍵字搜尋，直接列出公告
            let found = await desk.search(question)
            return Answer(text: "", sources: found.map(\.notice))
        }
        // 先用問題本身搜一次放進提示：模型不用工具也有東西可以看，少跑一趟
        let first = await desk.search(question)
        // 最相關的三則先讀好：模型有時搜到了卻不去讀，就說公告裡沒有寫
        var opened = ""
        for hit in first.prefix(3) {
            if let notice = await desk.open(hit.number) { opened += "\n\n【\(hit.number)號】\n\(describe(notice))" }
        }
        let rules = """
            你是高中的公告助理，只根據學校公告回答學生的問題。今天是 \(day(now))。
            逐句看公告內容，答案常常就在裡面（資格、分數、金額、地點、時間）。
            公告張貼日不是活動或報名的日期，不要拿來回答。不要猜，不要編日期、地點或網址。
            """
        // GenerationOptions 限制長度：模型偶爾會一直重複同一句
        let options = GenerationOptions(sampling: .greedy, maximumResponseTokens: 400)
        // 第一段不給工具：大部分的問題看附上的公告就夠，幾秒就有答案
        var reply = Reply(found: false, answer: "", noticeNumbers: [])
        if !opened.isEmpty {
            reply = try await LanguageModelSession(instructions: rules)
                .respond(to: "公告：\(opened)\n\n問題：\(question)", generating: Reply.self, options: options).content
        }
        // 第二段：附上的公告裡沒有答案，才讓模型自己換關鍵字搜尋、閱讀
        if !reply.found {
            let session = LanguageModelSession(tools: [SearchTool(desk: desk), ReadTool(desk: desk)], instructions: rules + """

                換不同的關鍵字用 searchNotices 找，最多找兩次；標題相關才用 readNotice 讀。都找不到就說公告裡沒有寫。
                """)
            reply = try await session.respond(to: "問題：\(question)\n\n已經搜過「\(question)」：\n\(Desk.describe(first))",
                                              generating: Reply.self, options: options).content
            if !reply.found { return Answer(text: "公告裡沒有寫。", sources: []) }
        }
        let text = reply.answer.trimmingCharacters(in: .whitespacesAndNewlines)
        return Answer(text: text, sources: await desk.cited(reply.noticeNumbers, answer: text),
                      hasUnknownDate: hasUnknownDate(text, read: await desk.opened, now: now))
    }

    /// 答案裡的每個日期，都要在讀過的公告裡找得到（張貼日不算）
    static func hasUnknownDate(_ answer: String, read: [Notice], now: Date) -> Bool {
        func days(_ mentions: [DateMention]) -> Set<Date> { Set(mentions.map { NoticeDates.taipei.startOfDay(for: $0.date) }) }
        let known = read.reduce(into: Set<Date>()) {
            $0.formUnion(days(NoticeDates.find(title: $1.title, content: $1.content, posted: $1.postedAt ?? now)))
        }
        return !days(NoticeDates.find(title: "", content: answer, posted: now)).isSubset(of: known)
    }

    /// 給模型看的一則公告。日期先由程式整理好，附在最前面
    static func describe(_ notice: Notice) -> String {
        let dates = NoticeDates.find(title: notice.title, content: notice.content, posted: notice.postedAt ?? .now).prefix(5)
            .map { "\(day($0.date))：\($0.quote.prefix(40))" }.joined(separator: "\n")
        return "標題：\(notice.title)\n" + (dates.isEmpty ? "" : "內文提到的日期：\n\(dates)\n") + "內容：\(notice.content.prefix(600))"
    }

    /// 工具共用的公告桌面：每則公告一個短編號，記住模型讀過哪些
    actor Desk {
        struct Hit: Sendable { let number: Int; let notice: Notice }

        private let notices: [Notice]
        private let onStep: @Sendable (Step) -> Void
        private var read: [Int] = []

        init(notices: [Notice], onStep: @escaping @Sendable (Step) -> Void) {
            self.notices = notices
            self.onStep = onStep
        }

        func search(_ query: String) -> [Hit] {
            let hits = Self.rank(query, notices).map { Hit(number: $0 + 1, notice: notices[$0]) }
            onStep(.search(query, found: hits.count))
            return hits
        }

        func open(_ number: Int) -> Notice? {
            guard notices.indices.contains(number - 1) else { return nil }
            let notice = notices[number - 1]
            if !read.contains(number) {
                read.append(number)
                onStep(.read(notice.title))
            }
            return notice
        }

        var opened: [Notice] { read.map { notices[$0 - 1] } }

        /// 模型說的來源只留它真的讀過的；都對不上就用讀過的那幾則，回答「沒有寫」的就不附
        func cited(_ numbers: [Int], answer: String) -> [Notice] {
            if answer.contains("沒有寫") || answer.contains("沒有關於") { return [] }
            let real = numbers.filter(read.contains)
            return (real.isEmpty ? read : real).reduce(into: [Int]()) { if !$0.contains($1) { $0.append($1) } }
                .prefix(3).map { notices[$0 - 1] }
        }

        static func describe(_ hits: [Hit]) -> String {
            hits.isEmpty ? "沒有找到" : hits.map { "\($0.number)號 \($0.notice.title.prefix(50))" }.joined(separator: "\n")
        }

        /// 中文沒有空格可以斷詞：把關鍵字切成兩個字一組，標題中的分數高、內文中的分數低
        static func rank(_ query: String, _ notices: [Notice], limit: Int = 6) -> [Int] {
            let characters = Array(query.lowercased().filter { $0.isLetter || $0.isNumber })
            guard !characters.isEmpty else { return [] }
            let common: Set<String> = ["什麼", "麼時", "時候", "有沒", "沒有", "可以", "怎麼", "哪些", "哪裡", "是不", "不是", "最近", "我要", "公告", "請問"]
            var grams = Set<String>()
            if characters.count == 1 { grams.insert(String(characters)) }
            for i in characters.indices.dropLast() { grams.insert(String(characters[i...i + 1])) }
            grams.subtract(common)
            return notices.enumerated().compactMap { index, notice -> (Int, Int)? in
                let title = notice.title.lowercased(), body = notice.content.lowercased(), tags = notice.tags.joined(separator: " ")
                let score = grams.reduce(0) { $0 + (title.contains($1) ? 4 : 0) + (tags.contains($1) ? 2 : 0) + (body.contains($1) ? 1 : 0) }
                return score > 1 ? (index, score) : nil
            }
            .sorted { $0.1 == $1.1 ? $0.0 < $1.0 : $0.1 > $1.1 }  // 一樣相關的，新的在前
            .prefix(limit).map(\.0)
        }
    }

    struct SearchTool: Tool {
        let desk: Desk
        let name = "searchNotices"
        let description = "用關鍵字搜尋學校公告，回傳公告編號和標題"

        @Generable
        struct Arguments {
            @Guide(description: "關鍵字，2 到 6 個字，例如：獎學金、段考、社團")
            var keyword: String
        }

        func call(arguments: Arguments) async throws -> String { Desk.describe(await desk.search(arguments.keyword)) }
    }

    struct ReadTool: Tool {
        let desk: Desk
        let name = "readNotice"
        let description = "讀一則公告的完整內容"

        @Generable
        struct Arguments {
            @Guide(description: "搜尋結果裡的公告編號")
            var number: Int
        }

        func call(arguments: Arguments) async throws -> String {
            guard let notice = await desk.open(arguments.number) else { return "沒有這個編號" }
            return NoticeAgent.describe(notice)
        }
    }
}
