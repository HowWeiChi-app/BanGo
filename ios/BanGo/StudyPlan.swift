// 讀書計畫：選一個考試、要考的科目、每天能讀多久，排出考前每天要讀什麼。
//
// 分兩步：
// 1. StudyPlanner 用規則排「哪一天、讀哪一科、多久、讀範圍裡的哪幾節」：
//    日期一定對、每科輪得到、範圍每一節都排到、考前一天總複習。
// 2. StudyPlanWriter 請手機上的 Apple Intelligence（FoundationModels，不連網、不花錢）
//    把每一次改寫成具體的做法（「2-1、2-2 課本例題重做」）。AI 寫的漏了該讀的節、次數對不上，
//    那一項就用規則寫的說法；手機不支援時全部用規則的說法。

import Foundation
import FoundationModels

nonisolated struct StudyTask: Codable, Hashable, Identifiable, Sendable {
    var id = UUID()
    var day: String          // "2027-01-12"
    var subject: String
    var task: String
    var minutes: Int
    var done = false
    /// 這次要讀的節（「讀懂內容」才有），重新排時讀完的就不再排
    var units: [String]?
    /// 哪一天打勾的（「我的」的紀錄用；舊資料沒有）
    var doneOn: String?
}

nonisolated struct StudyPlan: Codable, Sendable {
    var exam: String
    var examDay: String
    var subjects: [String]
    var ranges: [String: String] = [:]
    var weak: [String] = []
    var minutesPerDay: Int
    var tasks: [StudyTask] = []
    /// 有沒有任何一項是 AI 寫的
    var byAI = false
    /// 第一次排的那天：重新排時，階段（讀 → 寫題 → 複習）照原本的進度算，不會又從頭讀
    var start: String?

    func tasks(on day: String) -> [StudyTask] { tasks.filter { $0.day == day } }
    var days: [String] { Array(Set(tasks.map(\.day))).sorted() }
}

/// 一次讀書：哪天、哪科、多久、在整個準備期的哪個階段、讀哪幾節
nonisolated struct StudySlot: Equatable, Sendable {
    enum Phase: String, Sendable { case read, practice, review, final }
    var day: String
    var subject: String
    var minutes: Int
    var phase: Phase
    var units: [String] = []
}

/// 把「考試範圍」拆成一節一節
nonisolated enum StudyScope {
    /// 「2-1～2-4」→ 2-1、2-2、2-3、2-4；「L5–L7」→ L5、L6、L7；「第1～3課」→ 第1課、第2課、第3課；
    /// 用「、，,；;／/」分開的各算一項；看不懂的（例如跨章「2-1～3-2」）整段當一項，不亂猜。
    static func units(_ range: String) -> [String] {
        let dash = "[～~〜–—\\-至到]"
        var out: [String] = []
        for raw in range.split(whereSeparator: { "、，,；;／/\n".contains($0) }) {
            let part = raw.trimmingCharacters(in: .whitespaces)
            guard !part.isEmpty else { continue }
            if let m = part.wholeMatch(of: try! Regex("(\\d+)-(\\d+)\\s*\(dash)\\s*(\\d+)-(\\d+)")),
               let c1 = Int(m.output[1].substring ?? ""), let a = Int(m.output[2].substring ?? ""),
               let c2 = Int(m.output[3].substring ?? ""), let b = Int(m.output[4].substring ?? ""),
               c1 == c2, a < b, b - a < 20 {
                out += (a...b).map { "\(c1)-\($0)" }
            } else if let m = part.wholeMatch(of: try! Regex("(第|[A-Za-z]*)\\s*(\\d+)\\s*\(dash)\\s*(?:第|[A-Za-z]*)\\s*(\\d+)\\s*([課章節冊單元回]*)")),
                      let a = Int(m.output[2].substring ?? ""), let b = Int(m.output[3].substring ?? ""), a < b, b - a < 20 {
                let head = String(m.output[1].substring ?? ""), tail = String(m.output[4].substring ?? "")
                out += (a...b).map { "\(head)\($0)\(tail)" }
            } else {
                out.append(part)
            }
        }
        var seen = Set<String>()
        return out.filter { seen.insert($0).inserted }
    }
}

nonisolated enum StudyPlanner {
    /// 從 start 到考試前一天，每天切成幾段（每段約 40 分鐘），科目輪流排；弱科算兩份。
    /// 階段照 phaseStart（第一次排的那天）到考試的進度算；最後一天每段都是總複習。考試是今天或已經過了，回傳空的。
    static func slots(from start: String, phaseStart: String? = nil, examDay: String, subjects: [String],
                      weak: [String] = [], minutesPerDay: Int) -> [StudySlot] {
        guard !subjects.isEmpty, minutesPerDay > 0,
              let first = HomeworkDay.date(start), let exam = HomeworkDay.date(examDay) else { return [] }
        let calendar = NoticeDates.taipei
        let count = calendar.dateComponents([.day], from: first, to: exam).day ?? 0
        guard count > 0 else { return [] }
        let days = (0..<count).map { HomeworkDay.key(calendar.date(byAdding: .day, value: $0, to: first)!) }
        let origin = HomeworkDay.date(min(phaseStart ?? start, start)) ?? first
        let total = calendar.dateComponents([.day], from: origin, to: exam).day ?? count
        let offset = total - count

        let blocks = max(1, Int((Double(minutesPerDay) / 40).rounded()))
        let length = max(10, Int((Double(minutesPerDay) / Double(blocks) / 5).rounded()) * 5)

        // 輪流的順序：弱科出現兩次，分散開來
        var order: [String] = subjects
        for name in subjects where weak.contains(name) {
            let at = order.firstIndex(of: name)! + (order.count + 1) / 2
            order.insert(name, at: min(at, order.count))
        }

        var out: [StudySlot] = []
        var next = 0
        for (index, day) in days.enumerated() {
            let isLast = index == days.count - 1 && total > 1
            let position = index + offset
            let progress = total <= 1 ? 1 : Double(position) / Double(total - 1)
            let phase: StudySlot.Phase = isLast ? .final : progress < 0.45 ? .read : progress < 0.8 ? .practice : .review
            var today: [String] = []
            for _ in 0..<blocks {
                // 同一天盡量不要同一科兩次
                var pick = order[next % order.count]
                var tries = 0
                while today.contains(pick), tries < order.count, Set(order).count > today.count {
                    next += 1; tries += 1
                    pick = order[next % order.count]
                }
                next += 1
                today.append(pick)
                out.append(StudySlot(day: day, subject: pick, minutes: length, phase: phase))
            }
        }
        return out
    }

    /// 排一份計畫（還沒經過 AI）。keepDone：重新排，old 裡做完的留著、讀完的節不再排、今天做完的算進今天。
    static func build(_ setup: StudyPlan, old: StudyPlan?, keepDone: Bool, today: String) -> StudyPlan {
        let kept = keepDone ? (old?.tasks.filter(\.done) ?? []) : []
        let phaseStart = keepDone ? (old?.start ?? today) : today
        var slots = slots(from: today, phaseStart: phaseStart, examDay: setup.examDay, subjects: setup.subjects,
                          weak: setup.weak, minutesPerDay: setup.minutesPerDay)
        // 今天已經讀完的：先拿掉今天同一科的那段，沒有同一科才拿掉今天別的
        for task in kept where task.day == today {
            if let i = slots.firstIndex(where: { $0.day == today && $0.subject == task.subject })
                ?? slots.firstIndex(where: { $0.day == today }) {
                slots.remove(at: i)
            }
        }
        // 範圍拆成節，平均分給「讀懂內容」的那幾次；讀完的不再排
        for subject in setup.subjects {
            let all = StudyScope.units(setup.ranges[subject] ?? "")
            guard !all.isEmpty else { continue }
            let read = Set(kept.filter { $0.subject == subject }.flatMap { $0.units ?? [] })
            let left = all.filter { !read.contains($0) }
            let sessions = slots.indices.filter { slots[$0].subject == subject && slots[$0].phase == .read }
            if left.isEmpty {
                for i in sessions { slots[i].phase = .practice }  // 都讀過了，改寫題目
                continue
            }
            for (k, i) in sessions.enumerated() {
                let a = k * left.count / sessions.count, b = (k + 1) * left.count / sessions.count
                slots[i].units = b > a ? Array(left[a..<b]) : [left[min(a, left.count - 1)]]
            }
            // 讀的次數一次都沒有（天數太少）：第一次那科先讀完整個範圍
            if sessions.isEmpty, let i = slots.firstIndex(where: { $0.subject == subject }) {
                slots[i].units = left
            }
        }
        var plan = setup
        plan.start = phaseStart
        plan.byAI = false
        plan.tasks = kept + slots.map {
            StudyTask(day: $0.day, subject: $0.subject, task: plainTask($0, range: setup.ranges[$0.subject] ?? ""),
                      minutes: $0.minutes, units: $0.units.isEmpty ? nil : $0.units)
        }
        return plan
    }

    /// 沒有 AI 時的說法
    static func plainTask(_ slot: StudySlot, range: String) -> String {
        let r = range.trimmingCharacters(in: .whitespaces)
        let scope = r.isEmpty ? "" : "（\(r)）"
        if !slot.units.isEmpty { return "讀課本、整理重點：" + slot.units.joined(separator: "、") }
        switch slot.phase {
        case .read: return "讀課本、整理重點\(scope)"
        case .practice: return "寫練習題、對答案\(scope)"
        case .review: return "錯題訂正、複習筆記\(scope)"
        case .final: return "總複習：看重點和錯題"
        }
    }

    /// AI 寫的句子套上去：次數要剛好一樣。這幾種句子不用（保留規則的說法）：
    /// 該讀的節沒寫到、寫了範圍裡沒有的章節（AI 自己編的）。回傳用了幾句。
    @discardableResult
    static func apply(_ steps: [String], to plan: inout StudyPlan, at indices: [Int]) -> Int {
        guard steps.count == indices.count else { return 0 }
        var used = 0
        for (step, i) in zip(steps, indices) {
            let text = clean(step)
            let range = plan.ranges[plan.tasks[i].subject] ?? ""
            let allowed = StudyScope.units(range)
            let named = text.matches(of: chapter).map { String(text[$0.range]) }
            guard !text.isEmpty, (plan.tasks[i].units ?? []).allSatisfy({ text.contains($0) }),
                  named.allSatisfy({ n in range.contains(n) || allowed.contains { $0.contains(n) } }) else { continue }
            plan.tasks[i].task = text
            used += 1
        }
        if used > 0 { plan.byAI = true }
        return used
    }

    /// 像章節的寫法：2-1、第3課、L5、Ch 4
    nonisolated(unsafe) private static let chapter = /\d+-\d+|第\s*\d+\s*[課章節冊回]|\bL\d+|Ch\.?\s*\d+|Lesson\s*\d+/

    /// 拿掉模型照抄題目格式的開頭（「這次讀：」「寫題目：」「第 3 次」）和句尾的句號
    static func clean(_ step: String) -> String {
        var text = step.trimmingCharacters(in: .whitespacesAndNewlines)
        text = text.replacing(/^(第\s*\d+\s*次[：:，,\s]*)/, with: "")
        text = text.replacing(/^(這次讀|讀懂內容|寫題目|訂正複習|讀)[：:]\s*/, with: "")
        while let last = text.last, "。.，,".contains(last) { text.removeLast() }
        return text.trimmingCharacters(in: .whitespaces)
    }

    /// 科目沒排到的（天數太少）
    static func missing(_ plan: StudyPlan) -> [String] {
        plan.subjects.filter { name in !plan.tasks.contains { $0.subject == name } }
    }
}

// MARK: - AI 改寫每一次要做什麼

@Generable
nonisolated struct StudySteps {
    @Guide(description: "每一次要做的事，照順序，一次一句，25 個字以內，不要編號", .count(1...14))
    var steps: [String]
}

@MainActor
enum StudyPlanWriter {
    enum Status { case ready, unavailable(String) }
    /// 一科超過這麼多次就不請 AI（一次回答寫不了那麼多句），用規則的說法
    static let maxSessions = 14

    static var status: Status {
        let model = SystemLanguageModel.default
        switch model.availability {
        case .available:
            return model.supportsLocale(Locale(identifier: "zh-Hant-TW")) ? .ready : .unavailable(L("手機的 Apple Intelligence 還不支援中文", "Apple Intelligence doesn't support Chinese here yet"))
        case .unavailable(.deviceNotEligible):
            return .unavailable(L("這支手機不支援 Apple Intelligence", "This device doesn't support Apple Intelligence"))
        case .unavailable(.appleIntelligenceNotEnabled):
            return .unavailable(L("Apple Intelligence 沒有打開（設定 → Apple Intelligence 與 Siri）", "Turn on Apple Intelligence in Settings"))
        case .unavailable(.modelNotReady):
            return .unavailable(L("Apple Intelligence 還在下載，晚點再試", "Apple Intelligence is still downloading"))
        case .unavailable:
            return .unavailable(L("Apple Intelligence 現在不能用", "Apple Intelligence isn't available"))
        }
    }

    /// 一科一次請求：列出每一次的階段和該讀的節，請 AI 寫成具體做法
    static func write(subject: String, exam: String, range: String, tasks: [StudyTask]) async throws -> [String] {
        let lines = tasks.enumerated().map { k, task in
            let units = task.units.map { "，這次讀：" + $0.joined(separator: "、") } ?? ""
            return "第 \(k + 1) 次（\(phaseName(task))\(units)）"
        }
        let session = LanguageModelSession(instructions: """
            你是幫台灣高中生排考前讀書計畫的助手。用繁體中文。
            照給的次數，一次寫一句具體的讀書做法，句數要剛好一樣，順序照給的順序。
            有寫「這次讀」的，句子裡一定要原封不動寫出每一個要讀的節（例如「2-1、2-2 課本重點與例題」）。
            寫題目的寫具體題型（例如「課本習題＋講義基礎題」「克漏字與閱讀測驗」）；訂正複習寫「錯題訂正」「筆記再看一次」這類；總複習寫整個範圍的總整理。
            不要編造範圍裡沒有的章節，不要寫「基本概念」這種空話。每句 25 個字以內。
            """)
        let prompt = """
            考試：\(exam)。科目：\(subject)。考試範圍：\(range.isEmpty ? "沒寫" : range)。
            共 \(tasks.count) 次：
            \(lines.joined(separator: "\n"))
            """
        return try await session.respond(to: prompt, generating: StudySteps.self).content.steps
    }

    /// 從規則寫的說法看出是哪個階段
    nonisolated static func phaseName(_ task: StudyTask) -> String {
        if task.units != nil || task.task.hasPrefix("讀課本") { return "讀懂內容" }
        if task.task.hasPrefix("總複習") { return "總複習" }
        if task.task.hasPrefix("錯題") { return "訂正複習" }
        return "寫題目"
    }
}

// MARK: - 存檔

@MainActor @Observable
final class StudyPlanStore {
    private(set) var plan: StudyPlan?
    /// 正在請 AI 寫哪一科（nil 是沒在寫）
    private(set) var working: String?
    /// 上次排的時候 AI 沒用上的原因（顯示在頁面上）
    private(set) var note: String?
    private static let fileURL = URL.applicationSupportDirectory.appending(path: "studyplan.json")

    init() {
        plan = (try? Data(contentsOf: Self.fileURL)).flatMap { try? JSONDecoder().decode(StudyPlan.self, from: $0) }
    }

    /// 依設定排一份新的（從今天開始）。keepDone：重新排時，做完的那幾項留著。
    func make(_ setup: StudyPlan, keepDone: Bool = false, today: String = HomeworkDay.key(.now)) async {
        var next = StudyPlanner.build(setup, old: plan, keepDone: keepDone, today: today)
        note = nil
        switch StudyPlanWriter.status {
        case .ready:
            var failed = 0
            for subject in setup.subjects {
                let indices = next.tasks.indices.filter { !next.tasks[$0].done && next.tasks[$0].subject == subject }
                guard !indices.isEmpty, indices.count <= StudyPlanWriter.maxSessions else { continue }
                working = subject
                do {
                    let steps = try await StudyPlanWriter.write(subject: subject, exam: setup.exam, range: setup.ranges[subject] ?? "",
                                                               tasks: indices.map { next.tasks[$0] })
                    if StudyPlanner.apply(steps, to: &next, at: indices) == 0 { failed += 1 }
                } catch {
                    failed += 1
                }
            }
            working = nil
            if failed > 0 { note = L("有 \(failed) 科 AI 沒寫好，那幾科用基本的說法", "AI skipped \(failed) subject(s); used the basic wording") }
        case .unavailable(let why):
            note = why + L("，先用基本的排法", "; used the basic plan")
        }
        plan = next
        save()
    }

    func toggle(_ task: StudyTask) {
        guard let i = plan?.tasks.firstIndex(where: { $0.id == task.id }) else { return }
        plan?.tasks[i].done.toggle()
        // 「我的」的紀錄：打勾記在今天，取消減在打勾的那天（舊資料沒記到哪天就不動）
        if plan?.tasks[i].done == true {
            let today = HomeworkDay.key(.now)
            plan?.tasks[i].doneOn = today
            ActivityLog.shared.add(today, 1)
        } else {
            if let day = plan?.tasks[i].doneOn { ActivityLog.shared.add(day, -1) }
            plan?.tasks[i].doneOn = nil
        }
        save()
    }

    func clear() {
        plan = nil
        note = nil
        try? FileManager.default.removeItem(at: Self.fileURL)
    }

    private func save() {
        guard let plan else { return }
        try? FileManager.default.createDirectory(at: .applicationSupportDirectory, withIntermediateDirectories: true)
        try? JSONEncoder().encode(plan).write(to: Self.fileURL, options: .atomic)
    }
}
