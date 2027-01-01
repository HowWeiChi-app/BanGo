// 「代理人」分頁：上面可以問公告問題，下面是最近三件要做的事，全部的在「待辦」分頁。
// 「待辦」分頁：代理人從「我的公告」整理出來的待辦，快到期的在前面；下面是學校生活（行事曆、課表、學習歷程、讀書計畫）。
// 每一件都附公告的原句；要加進行事曆，得先在確認視窗按下去。內頁的「代理人整理」卡片也在這裡。
// 自己記的作業（Homework.swift）也排在同一張卡片裡，按「完成」才會拿掉，過期了也留著。

import SwiftUI

struct AgentView: View {
    @Environment(NoticeStore.self) private var store
    @Environment(AgentStore.self) private var agent
    @Environment(ClassroomStore.self) private var classroom
    @State private var scroller = ListScroller()
    @State private var question = ""
    @FocusState private var typing: Bool

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Ink.gap) {
                    askBox
                    if let talk = agent.talk { TalkCard(talk: talk) }
                    TodoList(limit: 3)
                }
                .pageContent()
                .background(ScrollViewFinder(scroller: scroller))
            }
            .scrollDismissesKeyboard(.immediately)
            .inkPage(scroller, tab: .agent)
            .navigationTitle(L("代理人", "Agent"))
        }
        .task { await classroom.refreshIfStale() }
        .task { if let question = Demo.question { agent.ask(question, notices: store.semesterNotices) } }
    }

    // MARK: 問問題

    private var askBox: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                TextField(L("問公告，例如：段考範圍？", "Ask about notices"), text: $question)
                    .focused($typing)
                    .submitLabel(.send)
                    .onSubmit(send)
                    .font(.app(.body))
                    .foregroundStyle(Color.ink)
                    .padding(.horizontal, 16)
                    .frame(maxWidth: .infinity, minHeight: Ink.control)
                    .contentShape(.capsule)
                    .onTapGesture { typing = true }
                    .outlinedHardShadow(radius: Ink.control / 2)
                if !question.trimmingCharacters(in: .whitespaces).isEmpty {
                    CircleButton(icon: "arrow.up", label: L("送出", "Send"), action: send)
                        .transition(.scale(scale: 0.72).combined(with: .opacity))
                }
            }
            .animation(.spring(duration: 0.3, bounce: 0.14), value: question.isEmpty)
            if agent.talk == nil {
                FlowLayout(spacing: 8, lineSpacing: 8) {
                    ForEach(suggestions, id: \.self) { text in
                        Button(text) { agent.ask(text, notices: store.semesterNotices) }
                            .buttonStyle(PillButtonStyle(compact: true))
                    }
                }
            }
        }
    }

    private var suggestions: [String] {
        [L("有什麼獎學金可以申請？", "Any scholarships open?"), L("段考範圍在哪裡看？", "Where is the exam scope?"),
         L("最近有什麼比賽？", "Any competitions?")]
    }

    private func send() {
        agent.ask(question, notices: store.semesterNotices)
        question = ""
        typing = false
    }
}

struct TodoView: View {
    @Environment(ClassroomStore.self) private var classroom
    @State private var scroller = ListScroller()
    /// 今天是哪一天：App 放著過夜再打開，學校卡片上的日期要跟著換
    @State private var today = HomeworkDay.key(.now)
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Ink.gap) {
                    ClosureBanner()
                    TodoList()
                    HomeworkEntryCard()
                    SchoolCard(today: today)
                    DoneHomeworkSection()
                }
                .pageContent()
                .background(ScrollViewFinder(scroller: scroller))
            }
            .inkPage(scroller, tab: .todo)
            .navigationTitle(L("待辦", "To-Dos"))
        }
        .task { await classroom.refreshIfStale() }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { today = HomeworkDay.key(.now) }
        }
    }
}

/// 接下來要做的事：公告、Classroom、自己記的作業排在一起。limit 有給就只放最前面幾件
struct TodoList: View {
    var limit: Int?
    @Environment(NoticeStore.self) private var store
    @Environment(AgentStore.self) private var agent
    @Environment(ClassroomStore.self) private var classroom
    @Environment(HomeworkStore.self) private var homework
    @Environment(Router.self) private var router
    @Environment(\.scenePhase) private var scenePhase
    /// 今天是哪一天：App 放著過夜再打開，「明天截止」要變成「今天截止」
    @State private var today = HomeworkDay.key(.now)
    @State private var editing: HomeworkEditing?
    @State private var confirming: AgentTask?

    private var tasks: [AgentTask] { agent.upcoming(in: store.myNotices, plus: classroom.upcoming) }

    var body: some View {
        VStack(alignment: .leading, spacing: Ink.gap) { list }
            .id(today)
            .taskConfirmation($confirming)
            .sheet(item: $editing) { HomeworkEditor(editing: $0) }
            .onChange(of: scenePhase) { _, phase in
                if phase == .active { today = HomeworkDay.key(.now) }
            }
    }

    /// 接下來要做的事裡的一件：公告或 Classroom 來的待辦，或自己記的作業
    private enum Item: Identifiable {
        case task(AgentTask)
        case homework(Homework)
        var id: String {
            switch self {
            case .task(let task): task.id
            case .homework(let item): "homework:\(item.id.uuidString)"
            }
        }
        /// 排順序用：作業算那一天的最後
        var date: Date {
            switch self {
            case .task(let task): task.date
            case .homework(let item): item.dueDate.addingTimeInterval(86399)
            }
        }
    }

    private var items: [Item] {
        (tasks.map(Item.task) + homework.open.map(Item.homework)).sorted { $0.date < $1.date }
    }

    // MARK: 待辦

    @ViewBuilder private var list: some View {
        let all = items, items = limit.map { Array(all.prefix($0)) } ?? all
        if items.isEmpty, agent.progress == nil {
            EmptyState(title: L("目前沒有要做的事", "Nothing to Do"), icon: "checkmark",
                       message: limit == nil
                           ? L("按下面的「加作業」記下老師交代的作業；訂閱的公告裡有快到的日期，也會出現在這裡。",
                               "Add homework below. Upcoming dates in your notices show up here too.")
                           : L("訂閱的公告裡有快到的日期，會出現在這裡。", "Upcoming dates in your notices show up here."))
            Text(status).font(.app(.footnote)).foregroundStyle(Color.inkSecondary).padding(.horizontal, 16)
        } else {
            SectionBox(header: L("接下來要做的事", "Coming Up"), footer: status, verticalPadding: 14) {
                if items.isEmpty { ProgressView().frame(maxWidth: .infinity) }
                ForEach(items) { item in
                    switch item {
                    case .task(let task):
                        // Classroom 的作業沒有公告；公告來的要找得到那則公告才放
                        let notice = store.semesterNotices.first { $0.id == task.noticeID }
                        if notice != nil || task.link != nil {
                            if item.id != items.first?.id { Divider().padding(.vertical, 14) }
                            TaskRow(task: task, notice: notice) { confirming = task }.transition(.opacity)
                        }
                    case .homework(let work):
                        if item.id != items.first?.id { Divider().padding(.vertical, 14) }
                        HomeworkRow(item: work) { editing = HomeworkEditing(work, isNew: false) } onAdd: { confirming = work.asTask }
                            .transition(.opacity)
                    }
                }
            }
            .animation(.easeOut(duration: 0.25), value: items.map(\.id))
            if all.count > items.count {
                Button(L("看全部 \(all.count) 件待辦", "All \(all.count) To-Dos")) { router.tab = .todo }
                    .buttonStyle(PillButtonStyle(compact: true))
            }
        }
    }

    private var status: String {
        if let progress = agent.progress {
            return L("正在讀公告…（\(progress.done)／\(progress.total)）", "Reading notices… (\(progress.done)/\(progress.total))")
        }
        if classroom.isLoading { return L("正在讀 Classroom 的作業…", "Reading Classroom work…") }
        let sources = [L("我的公告", "My Notices")] + (classroom.isSignedIn ? ["Classroom"] : []) + (homework.open.isEmpty ? [] : [L("你記的作業", "your homework")])
        let from = L("從「\(sources.joined(separator: "」、「"))」整理。", "From \(sources.joined(separator: ", ")). ")
        return switch NoticeAgent.status {
        case .ready: from + L("在手機上處理，不會上傳。", "Processed on this iPhone, never uploaded.")
        case .preparing: L("Apple Intelligence 還在下載，先列出公告裡的日期。", "Apple Intelligence is still downloading. Showing dates only.")
        case .turnedOff: L("打開系統設定的 Apple Intelligence，就能整理成待辦。現在先列出公告裡的日期。",
                           "Turn on Apple Intelligence in Settings for full summaries. Showing dates only.")
        case .unsupported: L("這台手機不支援 Apple Intelligence，先列出公告裡的日期。", "This iPhone doesn’t support Apple Intelligence. Showing dates only.")
        }
    }
}

/// 一件待辦：日期、要做什麼、公告原句，下面是加入行事曆、看公告、不用
private struct TaskRow: View {
    @Environment(Router.self) private var router
    @Environment(AgentStore.self) private var agent
    @Environment(\.openURL) private var openURL
    let task: AgentTask
    let notice: Notice?
    let onAdd: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            TaskSummary(task: task)
            Text(notice?.title ?? task.source ?? "")
                .font(.app(.footnote))
                .foregroundStyle(Color.inkSecondary)
                .lineLimit(1)
            HStack(spacing: 10) {
                Button(action: onAdd) { Label(L("加入行事曆", "Add"), systemImage: "calendar.badge.plus") }
                    .buttonStyle(PillButtonStyle(prominent: true, compact: true))
                if let notice {
                    Button(L("看公告", "Notice")) { router.open(notice, in: [notice]) }
                        .buttonStyle(PillButtonStyle(compact: true))
                } else if let link = task.link {
                    Button(L("看作業", "Open")) { openURL(link) }
                        .buttonStyle(PillButtonStyle(compact: true))
                }
                Spacer(minLength: 0)
                Button { agent.mark(task, .dismissed) } label: { BarIcon("xmark").frame(width: 36, height: 36) }
                    .buttonStyle(.press)
                    .accessibilityLabel(L("不用做這件事", "Dismiss"))
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// 待辦的日期、內容和原句
struct TaskSummary: View {
    let task: AgentTask

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            VStack(spacing: 0) {
                Text(L("\(parts.month!)月", monthName)).font(.app(.caption, .bold)).foregroundStyle(Color.inkSecondary)
                Text("\(parts.day!)").font(.app(.title, .bold)).monospacedDigit().foregroundStyle(Color.brand)
            }
            .frame(width: 54, height: 58)
            .background(Color.paper, in: .rect(cornerRadius: 14, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Color.inkOutline, lineWidth: Ink.line))
            .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 5) {
                Text(task.title).font(.app(.headline)).foregroundStyle(Color.ink)
                Text(when)
                    .font(.app(.subheadline, .semibold))
                    .foregroundStyle(daysLeft <= 2 ? Color.urgent : Color.brand)
                if !task.quote.isEmpty {
                    Text("「\(task.quote)」")
                        .font(.app(.footnote))
                        .foregroundStyle(Color.inkSecondary)
                        .lineLimit(3)
                }
            }
            Spacer(minLength: 0)
        }
        .accessibilityElement(children: .combine)
    }

    private var parts: DateComponents {
        NoticeDates.taipei.dateComponents([.month, .day, .weekday, .hour, .minute], from: task.date)
    }
    private var monthName: String { NoticeDates.taipei.shortMonthSymbols[parts.month! - 1] }

    private var daysLeft: Int {
        let calendar = NoticeDates.taipei
        return calendar.dateComponents([.day], from: calendar.startOfDay(for: .now), to: calendar.startOfDay(for: task.date)).day ?? 0
    }

    /// 例如「還有 3 天截止 · 週五 17:00」
    private var when: String {
        let left = switch daysLeft {
        case ..<0: L("已過期 \(-daysLeft) 天", "\(-daysLeft) days overdue")
        case 0: task.isDeadline ? L("今天截止", "Due today") : L("就是今天", "Today")
        case 1: task.isDeadline ? L("明天截止", "Due tomorrow") : L("明天", "Tomorrow")
        default: task.isDeadline ? L("還有 \(daysLeft) 天截止", "Due in \(daysLeft) days") : L("\(daysLeft) 天後", "In \(daysLeft) days")
        }
        let weekday = L("週" + ["日", "一", "二", "三", "四", "五", "六"][parts.weekday! - 1], NoticeDates.taipei.shortWeekdaySymbols[parts.weekday! - 1])
        let time = task.hasTime ? String(format: " %02d:%02d", parts.hour!, parts.minute!) : ""
        return "\(left) · \(weekday)\(time)"
    }
}

// MARK: - 問答

/// 一次問答：問題、代理人做了哪幾步、答案、來源公告
private struct TalkCard: View {
    @Environment(Router.self) private var router
    @Environment(AgentStore.self) private var agent
    let talk: AgentStore.Talk

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top, spacing: 8) {
                Text(talk.question).font(.app(.headline)).foregroundStyle(Color.ink)
                Spacer(minLength: 0)
                Button { agent.closeTalk() } label: { BarIcon("xmark").frame(width: 28, height: 28) }
                    .buttonStyle(.press)
                    .accessibilityLabel(L("關閉", "Close"))
            }
            VStack(alignment: .leading, spacing: 6) {
                ForEach(Array(talk.steps.enumerated()), id: \.offset) { _, step in
                    Label(text(step), systemImage: symbol(step)).lineLimit(1)
                }
                if talk.isRunning {
                    HStack(spacing: 8) {
                        ProgressView().controlSize(.small)
                        Text(L("想一下…", "Thinking…"))
                    }
                }
            }
            .font(.app(.footnote))
            .foregroundStyle(Color.inkSecondary)

            if talk.failed {
                Text(L("這題沒有回答出來，換個問法試試。", "Couldn’t answer that. Try rephrasing."))
                    .font(.app(.body)).foregroundStyle(Color.ink)
            }
            if let answer = talk.answer {
                let text = answer.text.isEmpty
                    ? (answer.sources.isEmpty ? L("沒有找到相關的公告", "No matching notices") : L("找到這幾則公告", "Found these notices"))
                    : answer.text
                Text(text).font(.app(.body)).foregroundStyle(Color.ink).lineSpacing(4).textSelection(.enabled)
                if answer.hasUnknownDate {
                    Label(L("有日期在公告裡對不到，請以原文為準。", "Some dates couldn’t be verified. Check the notice."),
                          systemImage: "exclamationmark.triangle")
                        .font(.app(.footnote, .semibold))
                        .foregroundStyle(Color.urgent)
                }
                ForEach(answer.sources) { notice in
                    Divider()
                    Button { router.open(notice, in: answer.sources) } label: {
                        HStack(spacing: 12) {
                            Text(notice.title).font(.app(.subheadline, .semibold)).foregroundStyle(Color.brand)
                                .lineLimit(2).multilineTextAlignment(.leading)
                            Spacer(minLength: 0)
                            Image(systemName: "chevron.right").font(.app(.footnote, .semibold)).foregroundStyle(Color.inkTertiary)
                        }
                        .contentShape(.rect)
                    }
                    .buttonStyle(.press)
                }
            }
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .outlinedHardShadow()
    }

    private func text(_ step: NoticeAgent.Step) -> String {
        switch step {
        case .search(let query, let found): L("搜尋「\(query)」，找到 \(found) 則", "Searched “\(query)”: \(found) found")
        case .read(let title): L("讀了「\(title)」", "Read “\(title)”")
        }
    }

    private func symbol(_ step: NoticeAgent.Step) -> String {
        if case .search = step { "magnifyingglass" } else { "doc.text" }
    }
}

// MARK: - 確認後加入行事曆

extension View {
    func taskConfirmation(_ task: Binding<AgentTask?>) -> some View {
        sheet(item: task) { TaskConfirmation(task: $0) }
    }
}

/// 加入行事曆前的確認：會寫進去什麼、什麼時候提醒，按了才加
private struct TaskConfirmation: View {
    @Environment(NoticeStore.self) private var store
    @Environment(AgentStore.self) private var agent
    @Environment(Router.self) private var router
    @Environment(\.dismiss) private var dismiss
    let task: AgentTask
    @State private var denied = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                Text(L("加入行事曆？", "Add to Calendar?")).font(.app(.title3, .bold)).foregroundStyle(Color.ink)
                TaskSummary(task: task)
                    .padding(18)
                    .outlinedHardShadow()
                Label(task.hasTime ? L("前一天同一時間提醒", "Reminder one day before") : L("前一天晚上 8 點提醒", "Reminder at 8 PM the day before"),
                      systemImage: "bell")
                    .font(.app(.subheadline))
                    .foregroundStyle(Color.inkSecondary)
                if denied {
                    Text(L("沒有加入。請到系統設定允許校板加入行程，再試一次。", "Not added. Allow calendar access in Settings, then try again."))
                        .font(.app(.subheadline)).foregroundStyle(Color.urgent)
                }
                Button(L("確認加入", "Add")) {
                    Task {
                        // 自己記的作業和 Classroom 的作業沒有公告，notice 是 nil
                        let notice = store.semesterNotices.first { $0.id == task.noticeID }
                        guard await agent.addToCalendar(task, notice: notice) else { denied = true; return }
                        dismiss()
                        router.showToast(L("已加入行事曆", "Added to Calendar"))
                    }
                }
                .buttonStyle(PillButtonStyle(prominent: true))
                Button(L("先不要", "Not Now")) { dismiss() }.buttonStyle(PillButtonStyle())
            }
            .padding(20)
            .padding(.top, 8)
        }
        .scrollBounceBehavior(.basedOnSize)
        .background { PaperPage().ignoresSafeArea() }
        .presentationDetents([.medium, .large])
        .calmSheet()
        .presentationDragIndicator(.visible)
    }
}

// MARK: - 內頁

/// 內頁的「代理人整理」：公告裡有還沒到的日期才放（NoticeArticle）。整理過就列出待辦，還沒就放一顆按鈕
struct AgentSection: View {
    @Environment(AgentStore.self) private var agent
    let notice: Notice
    @State private var confirming: AgentTask?

    var body: some View {
        ArticleSection(title: L("代理人整理", "From the Agent")) {
            let tasks = agent.tasks(for: notice)
            if agent.working.contains(notice.id) {
                HStack(spacing: 10) {
                    ProgressView()
                    Text(L("正在讀這則公告…", "Reading this notice…")).font(.app(.subheadline)).foregroundStyle(Color.inkSecondary)
                }
            } else if !agent.isReady(notice) {
                Button { Task { await agent.organize(notice) } } label: {
                    Label(L("整理成待辦", "Find To-Dos"), systemImage: "sparkles")
                }
                .buttonStyle(PillButtonStyle(compact: true))
            } else if tasks.isEmpty {
                Text(L("這則公告沒有你要做的事。", "Nothing for you to do here."))
                    .font(.app(.subheadline)).foregroundStyle(Color.inkSecondary)
            } else {
                ForEach(Array(tasks.enumerated()), id: \.element.id) { index, task in
                    if index > 0 { Divider().padding(.vertical, 14) }
                    VStack(alignment: .leading, spacing: 12) {
                        TaskSummary(task: task)
                        if agent.handled(task) == .added {
                            Label(L("已加入行事曆", "In Your Calendar"), systemImage: "checkmark")
                                .font(.app(.subheadline, .semibold)).foregroundStyle(Color.brand)
                        } else {
                            Button { confirming = task } label: { Label(L("加入行事曆", "Add"), systemImage: "calendar.badge.plus") }
                                .buttonStyle(PillButtonStyle(prominent: true, compact: true))
                        }
                    }
                }
            }
        }
        .taskConfirmation($confirming)
    }
}
