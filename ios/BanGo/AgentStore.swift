// 代理人的狀態：整理到哪裡、有哪些待辦、哪些已經處理、問了什麼。整理好的結果存在手機上，同一則公告不會重做。
// 寫進行事曆一定是使用者按了確認才做；只要「加入行程」的權限，看不到使用者原本的行程。

import EventKit
import Foundation
import Observation

@Observable
final class AgentStore {
    enum Handled: String, Codable { case added, dismissed }

    struct Talk: Identifiable {
        let id = UUID()
        let question: String
        var steps: [NoticeAgent.Step] = []
        var answer: NoticeAgent.Answer?
        var failed = false
        var isRunning: Bool { answer == nil && !failed }
    }

    /// 一則公告整理的結果；公告改了（stamp 不同），或之前沒有模型、現在有了，就重做
    private struct Entry: Codable {
        let stamp: String
        let byModel: Bool
        let tasks: [AgentTask]
    }
    private struct Saved: Codable {
        var entries: [String: Entry] = [:]
        var handled: [String: Handled] = [:]
    }

    private var saved: Saved { didSet { persist() } }
    /// 正在整理第幾則、總共幾則；沒在整理時是 nil
    private(set) var progress: (done: Int, total: Int)?
    private(set) var working: Set<Notice.ID> = []
    private(set) var talk: Talk?

    @ObservationIgnored private var sweep: Task<Void, Never>?
    @ObservationIgnored private var asking: Task<Void, Never>?
    private static let fileURL = URL.applicationSupportDirectory.appending(path: "agent.json")

    init() {
        saved = (try? Data(contentsOf: Self.fileURL)).flatMap { try? JSONDecoder().decode(Saved.self, from: $0) } ?? Saved()
    }

    private func persist() {
        try? FileManager.default.createDirectory(at: .applicationSupportDirectory, withIntermediateDirectories: true)
        try? JSONEncoder().encode(saved).write(to: Self.fileURL, options: .atomic)
    }

    // MARK: - 待辦

    /// 還沒處理、還沒過期的待辦，快到期的在前面。不同公告講同一天的同一件事只留一個
    /// extra：不是公告來的待辦（Classroom 的作業），一起排
    func upcoming(in notices: [Notice], plus extra: [AgentTask] = []) -> [AgentTask] {
        var seen = Set<String>()
        return (notices.flatMap(tasks(for:)) + extra)
            .filter { saved.handled[$0.id] == nil && !$0.isOver() }
            .sorted { $0.date < $1.date }
            // 加上課名：兩門課同時截止的「作業一」要分開；公告沒有課名，跟以前一樣
            .filter { seen.insert("\($0.date.timeIntervalSince1970)|\($0.title)|\($0.source ?? "")").inserted }
    }

    func tasks(for notice: Notice) -> [AgentTask] { entry(for: notice)?.tasks.filter { !$0.isOver() } ?? [] }
    func isReady(_ notice: Notice) -> Bool { entry(for: notice) != nil }
    func handled(_ task: AgentTask) -> Handled? { saved.handled[task.id] }
    func mark(_ task: AgentTask, _ value: Handled?) { saved.handled[task.id] = value }

    private func entry(for notice: Notice) -> Entry? {
        guard let entry = saved.entries[notice.id], entry.stamp == Self.stamp(notice) else { return nil }
        return entry
    }

    /// 內容有沒有改過：Swift 的 hashValue 每次開 App 都不一樣，所以自己算
    private static func stamp(_ notice: Notice) -> String {
        var hash: UInt64 = 0xcbf29ce484222325
        for byte in (notice.title + "\n" + notice.content).utf8 { hash = (hash ^ UInt64(byte)) &* 0x100000001b3 }
        return String(hash, radix: 16)
    }

    /// 把還沒整理的公告一則一則整理完。換學校、公告更新時重新開始，做好的不會重做
    func sync(_ notices: [Notice]) {
        sweep?.cancel()
        let hasModel = NoticeAgent.status == .ready
        let pending = notices.filter { notice in
            guard let entry = entry(for: notice) else { return true }
            return hasModel && !entry.byModel
        }
        guard !pending.isEmpty else { progress = nil; return }
        sweep = Task {
            // 沒有未來日期的不用問模型，一瞬間就好，先做完；進度只算要問模型的
            let split = await Self.split(pending)
            guard !Task.isCancelled else { return }
            store([:].merging(split.quick.map { ($0.id, Entry(stamp: Self.stamp($0), byModel: true, tasks: [])) }) { $1 })
            progress = split.slow.isEmpty ? nil : (0, split.slow.count)
            for (index, notice) in split.slow.enumerated() {
                await organize(notice)
                if Task.isCancelled { return }
                progress = (index + 1, split.slow.count)
            }
            progress = nil
        }
    }

    @concurrent
    private static func split(_ notices: [Notice]) async -> (quick: [Notice], slow: [Notice]) {
        var quick: [Notice] = [], slow: [Notice] = []
        for notice in notices {
            if NoticeAgent.candidates(for: notice).isEmpty { quick.append(notice) } else { slow.append(notice) }
        }
        return (quick, slow)
    }

    /// 整理一則
    func organize(_ notice: Notice) async {
        guard working.insert(notice.id).inserted else { return }
        defer { working.remove(notice.id) }
        let hasModel = NoticeAgent.status == .ready
        guard let tasks = try? await NoticeAgent.tasks(for: notice), !Task.isCancelled else { return }
        store([notice.id: Entry(stamp: Self.stamp(notice), byModel: hasModel, tasks: tasks)])
    }

    private func store(_ entries: [String: Entry]) {
        guard !entries.isEmpty else { return }
        saved.entries.merge(entries) { $1 }
    }

    // MARK: - 問問題

    func ask(_ question: String, notices: [Notice]) {
        let question = question.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !question.isEmpty else { return }
        asking?.cancel()
        let talk = Talk(question: question)
        self.talk = talk
        asking = Task {
            let answer = try? await NoticeAgent.ask(question, notices: notices) { step in
                Task { @MainActor in
                    if self.talk?.id == talk.id { self.talk?.steps.append(step) }
                }
            }
            guard self.talk?.id == talk.id, !Task.isCancelled else { return }
            if let answer { self.talk?.answer = answer } else { self.talk?.failed = true }
        }
    }

    func closeTalk() {
        asking?.cancel()
        talk = nil
    }

    func schoolChanged() {
        closeTalk()
        sweep?.cancel()
        progress = nil
    }

    // MARK: - 行事曆

    /// 加進 iPhone 的行事曆，回傳有沒有成功。截止日前一天晚上 8 點提醒，活動前一天同一時間提醒
    /// notice 是 nil 的是 Classroom 的作業：備註寫課名，網址是作業的頁面
    func addToCalendar(_ task: AgentTask, notice: Notice?) async -> Bool {
        let store = EKEventStore()
        guard (try? await store.requestWriteOnlyAccessToEvents()) == true else { return false }
        let event = EKEvent(eventStore: store)
        event.title = task.isDeadline ? L("截止：\(task.title)", "Due: \(task.title)") : task.title
        event.notes = [notice?.title ?? task.source ?? "", task.quote].filter { !$0.isEmpty }.joined(separator: "\n\n")
        event.url = notice?.webURL ?? task.link
        event.calendar = store.defaultCalendarForNewEvents
        event.startDate = task.date
        if task.hasTime {
            event.timeZone = NoticeDates.taipei.timeZone
            event.endDate = task.isDeadline ? task.date : task.date.addingTimeInterval(3600)
            event.addAlarm(EKAlarm(relativeOffset: -86400))
        } else {
            event.isAllDay = true
            event.endDate = task.date
            event.addAlarm(EKAlarm(relativeOffset: -4 * 3600))
        }
        do { try store.save(event, span: .thisEvent) } catch { return false }
        mark(task, .added)
        return true
    }
}
