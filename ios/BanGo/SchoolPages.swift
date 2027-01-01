// 學校生活的畫面：代理人頁上的停課消息和「學校」卡片，以及從卡片打開的行事曆、課表、學習歷程三個子頁。
// 子頁跟設定的子頁一樣從右邊疊上來（Router.open(_: SchoolPage)），往右滑回去。資料在 SchoolLife.swift。

import SwiftUI
import PhotosUI
import Vision

enum SchoolPage: String {
    case calendar, timetable, portfolio, studyPlan

    @MainActor var title: String {
        switch self {
        case .calendar: L("行事曆", "Calendar")
        case .timetable: L("課表", "Timetable")
        case .portfolio: L("學習歷程", "Portfolio")
        case .studyPlan: L("讀書計畫", "Study Plan")
        }
    }

    var symbol: String {
        switch self {
        case .calendar: "calendar"
        case .timetable: "tablecells.fill"
        case .portfolio: "folder.fill"
        case .studyPlan: "list.bullet.clipboard.fill"
        }
    }
}

// MARK: - 代理人頁上的兩塊

/// 停班停課消息：總處頁面上學校那個縣市有寫東西才出現，原文照登，今天明天換成日期
struct ClosureBanner: View {
    @Environment(ClosureStore.self) private var closure
    @Environment(\.openURL) private var openURL

    var body: some View {
        if let news = closure.news {
            let lines = news.lines()
            if !lines.isEmpty {
                Button { openURL(ClosureParser.pageURL) } label: {
                    VStack(alignment: .leading, spacing: 8) {
                        let closed = lines.contains { $0.contains("停止上課") }
                        Label(closed ? L("停課 · \(news.county)", "Classes cancelled · \(news.county)") : L("停班停課消息 · \(news.county)", "Typhoon notice · \(news.county)"),
                              systemImage: closed ? "exclamationmark.triangle.fill" : "info.circle.fill")
                            .font(.app(.subheadline, .bold))
                            .foregroundStyle(closed ? Color.urgent : Color.brand)
                        ForEach(lines, id: \.self) { line in
                            Text(line).font(.app(.title3, .bold)).foregroundStyle(Color.ink).multilineTextAlignment(.leading)
                        }
                        Text(source(news)).font(.app(.footnote)).foregroundStyle(Color.inkSecondary)
                    }
                    .padding(18)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .outlinedHardShadow(border: lines.contains { $0.contains("停止上課") } ? .urgent : nil)
                }
                .buttonStyle(.pressCard)
            }
        }
    }

    private func source(_ news: ClosureNews) -> String {
        let parts = NoticeDates.taipei.dateComponents([.month, .day, .hour, .minute], from: news.updated)
        let time = String(format: "%d/%d %02d:%02d", parts.month!, parts.day!, parts.hour!, parts.minute!)
        let stale = closure.failed ? L("，剛剛沒讀到新的", ", couldn’t refresh") : ""
        return L("人事行政總處 \(time) 更新\(stale)。點這裡看原文", "DGPA, updated \(time)\(stale). Tap for the source")
    }
}

/// 「學校」卡片：行事曆下一件事、明天的課、學習歷程下一個截止日，點了打開子頁
struct SchoolCard: View {
    @Environment(Router.self) private var router
    @Environment(SchoolCalendarStore.self) private var calendar
    @Environment(TimetableStore.self) private var timetable
    @Environment(PortfolioStore.self) private var portfolio
    @Environment(HomeworkStore.self) private var homework
    @Environment(StudyPlanStore.self) private var study
    private var grade: Int? { GradeSetting.shared.grade }
    let today: String

    var body: some View {
        SectionBox(header: L("學校", "School"), verticalPadding: 6) {
            link(.calendar, calendarDetail)
            RowDivider(inset: 42)
            link(.timetable, timetableDetail)
            RowDivider(inset: 42)
            link(.portfolio, portfolioDetail)
            RowDivider(inset: 42)
            link(.studyPlan, studyDetail)
        }
    }

    private var calendarDetail: String {
        guard AppSettings.shared.school.hasData else { return L("沒有選學校", "No school selected") }
        guard calendar.file != nil else { return L("這間學校的行事曆還沒整理好", "Not available for this school yet") }
        guard grade != nil else { return L("先選年級，只看你用得到的", "Pick your grade first") }
        guard let next = calendar.upcoming(for: grade, from: today).first else { return L("這學期沒有了", "Nothing left this term") }
        return "\(DayText.short(next.date)) \(next.title)"
    }

    /// 放學後看明天的課，上課日白天看今天的；有那一科的作業還沒交就提一下
    private var timetableDetail: String {
        let table = timetable.table
        guard !table.isEmpty else { return L("還沒填，點這裡填課表", "Tap to fill in") }
        // 填了上課時間、今天又是上課日：說現在或下一節是什麼
        if !calendar.offDays.contains(today), let now = table.current() {
            let start = table.starts[now.period] ?? ""
            return now.isNow ? L("現在第 \(now.period) 節：\(now.subject)", "Now: \(now.subject)")
                             : L("下一節 \(start) 第 \(now.period) 節：\(now.subject)", "Next at \(start): \(now.subject)")
        }
        let hour = NoticeDates.taipei.component(.hour, from: .now)
        let offset = hour >= 16 ? 1 : 0
        guard let (label, day) = nextSchoolDay(from: offset) else { return "" }
        let subjects = table.subjects(on: day)
        let owed = homework.open.filter { work in !work.subject.isEmpty && subjects.contains { $0.contains(work.subject) || work.subject.contains($0) } }
        let list = subjects.prefix(4).joined(separator: "、") + (subjects.count > 4 ? "…" : "")
        let note = owed.isEmpty ? "" : L("，\(owed.count) 項作業還沒交", ", \(owed.count) unfinished")
        return "\(label)：\(list)\(note)"
    }

    private func nextSchoolDay(from offset: Int) -> (String, Int)? {
        let off = calendar.offDays
        for add in offset...(offset + 14) {
            let date = NoticeDates.taipei.date(byAdding: .day, value: add, to: .now) ?? .now
            if !off.contains(HomeworkDay.key(date)), let day = Timetable.weekday(of: date) {
                let label = add == 0 ? L("今天", "Today") : add == 1 ? L("明天", "Tomorrow")
                    : add < 7 ? L("週" + "一二三四五".map(String.init)[day - 1], "Day \(day)") : DayText.short(HomeworkDay.key(date))
                return (label, day)
            }
        }
        return nil
    }

    private var portfolioDetail: String {
        guard grade != nil else { return L("先選年級，才知道你的截止日", "Pick your grade first") }
        guard let next = portfolio.deadlines(calendar: calendar.portfolioEvents(for: grade), today: today).first else {
            return L("沒有快到的截止日", "No deadlines coming up")
        }
        return "\(DayText.short(next.due)) \(next.title)"
    }

    private var studyDetail: String {
        let day = today
        let now = HomeworkDay.date(today) ?? .now
        if let plan = study.plan, plan.examDay >= day {
            let tasks = plan.tasks(on: day)
            if tasks.isEmpty { return L("\(plan.exam)：今天沒排", "\(plan.exam): nothing today") }
            let left = tasks.filter { !$0.done }
            if left.isEmpty { return L("今天的都讀完了", "All done for today") }
            return L("今天 \(left.count) 項：", "Today: ") + left.map(\.subject).joined(separator: "、")
        }
        if let exam = calendar.upcoming(for: grade).first(where: { $0.kind == "exam" && HomeworkDay.offset($0.date, now: now) > 0 }) {
            return L("\(exam.title)還有 \(HomeworkDay.offset(exam.date, now: now)) 天，幫你排", "\(exam.title) is coming — plan it")
        }
        return L("選一個考試，排每天讀什麼", "Pick an exam and plan each day")
    }

    private func link(_ page: SchoolPage, _ detail: String) -> some View {
        Button { router.open(page) } label: {
            HStack(spacing: 12) {
                Image(systemName: page.symbol)
                    .font(.app(.subheadline, .semibold))
                    .foregroundStyle(Color.onBrand)
                    .frame(width: 30, height: 30)
                    .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.brand))
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(page.title).font(.app(.headline)).foregroundStyle(Color.ink)
                    Text(detail).font(.app(.footnote, .semibold)).foregroundStyle(Color.inkSecondary).lineLimit(1)
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right").font(.app(.footnote, .semibold)).foregroundStyle(Color.inkTertiary).accessibilityHidden(true)
            }
            .padding(.vertical, 10)
            .contentShape(.rect)
        }
        .buttonStyle(.press)
        .accessibilityElement(children: .combine)
    }
}

/// 日期的寫法
enum DayText {
    /// "12/30（三）"
    @MainActor static func short(_ key: String) -> String {
        guard let date = HomeworkDay.date(key) else { return key }
        let parts = NoticeDates.taipei.dateComponents([.month, .day, .weekday], from: date)
        return L("\(parts.month!)/\(parts.day!)（\(["日", "一", "二", "三", "四", "五", "六"][parts.weekday! - 1])）",
                 "\(parts.month!)/\(parts.day!)")
    }

    /// 一段期間："1/18–1/19"
    @MainActor static func range(_ event: SchoolEvent) -> String {
        guard let end = event.end, let a = HomeworkDay.date(event.date), let b = HomeworkDay.date(end) else { return short(event.date) }
        let x = NoticeDates.taipei.dateComponents([.month, .day], from: a), y = NoticeDates.taipei.dateComponents([.month, .day], from: b)
        return "\(x.month!)/\(x.day!)–\(y.month!)/\(y.day!)"
    }
}

// MARK: - 子頁的外框

struct SchoolSubpage: View {
    @Environment(Router.self) private var router
    let page: SchoolPage
    @State private var scroller = ListScroller()

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Ink.gap) {
                    switch page {
                    case .calendar: CalendarPage()
                    case .timetable: TimetablePage()
                    case .portfolio: PortfolioPage()
                    case .studyPlan: StudyPlanPage()
                    }
                }
                .pageContent()
            }
            .inkPage(scroller, tab: nil)
            .navigationTitle(page.title)
        }
        .inkBar {
            CircleButton(icon: "chevron.left", label: L("返回", "Back")) { router.back() }
        } trailing: { EmptyView() }
    }
}

/// 選年級：行事曆和學習歷程都用這一列
struct GradePickerRow: View {
    @Bindable private var grade = GradeSetting.shared

    var body: some View {
        MenuPickerRow(title: L("年級", "Grade"),
                      selection: Binding(get: { grade.grade ?? 0 }, set: { grade.set($0 == 0 ? nil : $0) }),
                      options: [(0, L("全部年級", "All grades"))] + (1...3).map { ($0, GradeSetting.name($0)) })
    }
}

// MARK: - 行事曆

/// 自己畫的月曆：每天下面的點是那天有事（考試紅、放假主色、其他灰），下面列出這個月的事
private struct CalendarPage: View {
    @Environment(SchoolCalendarStore.self) private var calendar
    @State private var month = Self.monthStart(.now)
    @State private var picked: String?
    private var grade: Int? { GradeSetting.shared.grade }
    private let today = HomeworkDay.key(.now)

    var body: some View {
        SectionBox(footer: gradeNote) { GradePickerRow() }
        if let file = calendar.file {
            SectionBox(verticalPadding: 14) { monthGrid }
            let list = shown
            SectionBox(header: listHeader, footer: L("\(file.terms) 學期行事曆，整理自學校公布的 PDF。若有更動，以學校公告為準。",
                                                    "From the school’s \(file.terms) calendar. Check school notices for changes."),
                       verticalPadding: 6) {
                if list.isEmpty {
                    Text(L("這段時間沒有\(grade.map { GradeSetting.name($0) } ?? "")的事", "Nothing on"))
                        .font(.app(.body)).foregroundStyle(Color.inkSecondary).sectionRow()
                }
                ForEach(Array(list.enumerated()), id: \.element.id) { index, event in
                    if index > 0 { Divider() }
                    EventRow(event: event, showGrades: grade == nil)
                }
            }
        } else {
            EmptyState(title: L("還沒有行事曆", "No Calendar Yet"), icon: "calendar",
                       message: AppSettings.shared.school.hasData ? L("這間學校的行事曆還沒整理進校板。", "This school’s calendar isn’t in BanGo yet.")
                                                                  : L("到設定選一間學校，就有那間的行事曆。", "Pick a school in Settings to see its calendar.")) { EmptyView() }
        }
    }

    private var gradeNote: String {
        if let grade { return L("只顯示\(GradeSetting.name(grade))和全校的事，8 月會自己升一級。", "Showing your grade and whole-school events.") }
        return L("選了年級，就只顯示那個年級用得到的事。", "Pick a grade to hide other grades’ events.")
    }

    private var listHeader: String {
        if let picked { return DayText.short(picked) }
        let parts = NoticeDates.taipei.dateComponents([.month], from: month)
        return L("\(parts.month!) 月", NoticeDates.taipei.monthSymbols[parts.month! - 1])
    }

    /// 點了哪一天就只列那天；沒點就列這個月還沒過的（看以前的月份就整個月）
    private var shown: [SchoolEvent] {
        let events = calendar.events(for: grade)
        if let picked { return events.filter { $0.covers(picked) } }
        let first = HomeworkDay.key(month)
        let last = HomeworkDay.key(NoticeDates.taipei.date(byAdding: DateComponents(month: 1, day: -1), to: month) ?? month)
        let from = max(first, today) <= last ? max(first, today) : first
        return events.filter { $0.last >= from && $0.date <= last }
    }

    private var monthGrid: some View {
        let parts = NoticeDates.taipei.dateComponents([.year, .month], from: month)
        let events = calendar.events(for: grade)
        return VStack(spacing: 8) {
            HStack {
                Text(L("\(String(parts.year!)) 年 \(parts.month!) 月", "\(NoticeDates.taipei.monthSymbols[parts.month! - 1]) \(String(parts.year!))"))
                    .font(.app(.title3, .bold)).foregroundStyle(Color.ink)
                Spacer()
                Button { move(-1) } label: { BarIcon("chevron.left") }.buttonStyle(.press).accessibilityLabel(L("上個月", "Previous month"))
                Button { move(1) } label: { BarIcon("chevron.right") }.buttonStyle(.press).accessibilityLabel(L("下個月", "Next month"))
            }
            HStack(spacing: 6) {
                ForEach(["一", "二", "三", "四", "五", "六", "日"], id: \.self) { name in
                    Text(name).font(.app(.caption2, .bold)).foregroundStyle(Color.inkSecondary).frame(maxWidth: .infinity)
                }
            }
            .accessibilityHidden(true)
            let days = gridDays
            ForEach(0..<(days.count / 7), id: \.self) { week in
                HStack(spacing: 6) {
                    ForEach(0..<7, id: \.self) { column in
                        cell(days[week * 7 + column], events: events)
                    }
                }
            }
        }
    }

    private func cell(_ key: String?, events: [SchoolEvent]) -> some View {
        Group {
            if let key {
                let on = events.filter { $0.covers(key) }
                let off = on.contains { $0.kind == "off" }
                Button { picked = picked == key ? nil : key } label: {
                    // 捲字「學習日曆」的格子：圓角方塊，有事的那天塗上那件事的顏色，今天加一圈框
                    let kinds = Array(Set(on.map(\.kind)).sorted { Self.rank($0) < Self.rank($1) })
                    let shape = RoundedRectangle(cornerRadius: 8, style: .continuous)
                    shape
                        .fill(key == picked ? Color.brand : kinds.first.map { Self.color($0).opacity(0.22) } ?? Color.secondary.opacity(0.10))
                        .overlay(shape.strokeBorder(key == today ? Color.primary : .clear, lineWidth: 1.5))
                        .overlay {
                            VStack(spacing: 2) {
                                Text("\(Int(key.suffix(2))!)")
                                    .font(.app(.subheadline, key == today ? .bold : .semibold))
                                    .monospacedDigit()
                                    .foregroundStyle(key == picked ? Color.onBrand : off ? Color.brand : Color.ink)
                                HStack(spacing: 3) {
                                    ForEach(kinds.prefix(3), id: \.self) { kind in
                                        Circle().fill(key == picked ? Color.onBrand : Self.color(kind)).frame(width: 4, height: 4)
                                    }
                                }
                                .frame(height: 4)
                            }
                        }
                        .frame(height: 44)
                        .frame(maxWidth: .infinity)
                        .contentShape(.rect)
                }
                .buttonStyle(.press)
                .accessibilityLabel("\(DayText.short(key))\(on.isEmpty ? "" : "，" + on.map(\.title).joined(separator: "、"))")
            } else {
                Color.clear.frame(maxWidth: .infinity, minHeight: 44)
            }
        }
    }

    /// 一天有好幾件事時，格子塗哪一件的顏色：考試最優先
    static func rank(_ kind: String) -> Int { ["exam", "off", "due"].firstIndex(of: kind) ?? 3 }

    static func color(_ kind: String) -> Color {
        switch kind {
        case "exam": .urgent
        case "off": .brand
        case "due": .orange
        default: .inkSecondary
        }
    }

    /// 這個月每一格：一週從週一開始（跟捲字的學習日曆一樣），前面補空格，補滿整週
    private var gridDays: [String?] {
        let calendar = NoticeDates.taipei
        let lead = (calendar.component(.weekday, from: month) + 5) % 7
        let count = calendar.range(of: .day, in: .month, for: month)?.count ?? 30
        var days: [String?] = Array(repeating: nil, count: lead)
        for day in 0..<count { days.append(HomeworkDay.key(calendar.date(byAdding: .day, value: day, to: month)!)) }
        while days.count % 7 != 0 { days.append(nil) }
        return days
    }

    private func move(_ months: Int) {
        picked = nil
        month = NoticeDates.taipei.date(byAdding: .month, value: months, to: month) ?? month
    }

    private static func monthStart(_ date: Date) -> Date {
        NoticeDates.taipei.date(from: NoticeDates.taipei.dateComponents([.year, .month], from: date)) ?? date
    }
}

private struct EventRow: View {
    let event: SchoolEvent
    let showGrades: Bool

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Circle().fill(CalendarPage.color(event.kind)).frame(width: 8, height: 8).alignmentGuide(.firstTextBaseline) { $0[.bottom] - 1 }
            VStack(alignment: .leading, spacing: 3) {
                Text(event.title).font(.app(.headline)).foregroundStyle(Color.ink)
                Text(detail).font(.app(.footnote, .semibold)).foregroundStyle(Color.inkSecondary)
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, 10)
        .accessibilityElement(children: .combine)
    }

    private var detail: String {
        var parts = [DayText.range(event), kindName]
        if showGrades, !event.grades.isEmpty { parts.append(event.grades.map(GradeSetting.name).joined(separator: "、")) }
        return parts.joined(separator: " · ")
    }

    private var kindName: String {
        switch event.kind {
        case "exam": L("考試", "Exam")
        case "off": L("放假", "Day off")
        case "due": L("截止", "Deadline")
        default: L("活動", "Event")
        }
    }
}

// MARK: - 課表

private struct TimetablePage: View {
    @Environment(TimetableStore.self) private var store
    @State private var editingCell: CellRef?
    @State private var editingTime: Int?
    @State private var photo: PhotosPickerItem?
    @State private var reading = false
    @State private var readFailed = false

    struct CellRef: Identifiable, Hashable {
        let day: Int, period: Int
        var id: String { "\(day)-\(period)" }
    }

    var body: some View {
        SectionBox(footer: L("點格子填科目。科目跟作業的科目一樣時，加作業會自動選下一堂課那天。", "Tap a cell to set the subject."), verticalPadding: 12) {
            grid
        }
        SectionBox(header: L("上課時間", "Bell Times"), footer: L("填了才知道現在是第幾節。各校時間不同，照學校的作息表填。",
                                                             "Fill these in from your school’s bell schedule."), verticalPadding: 6) {
            ForEach(1...store.table.periods, id: \.self) { period in
                if period > 1 { Divider() }
                Button { editingTime = period } label: {
                    HStack {
                        Text(L("第 \(period) 節", "Period \(period)")).foregroundStyle(Color.ink)
                        Spacer()
                        Text(timeText(period)).foregroundStyle(Color.inkSecondary).monospacedDigit()
                    }
                    .font(.app(.body)).sectionRow().contentShape(.rect)
                }
                .buttonStyle(.press)
            }
        }
        SectionBox(footer: readFailed ? L("照片裡找不到課表的星期和節次，請自己填。", "Couldn’t find a timetable in that photo.")
                                      : L("從照片讀出來的會先填進格子，請再看一次有沒有讀錯。", "Check the result after reading a photo.")) {
            PhotosPicker(selection: $photo, matching: .images) { photoLabel }
            .buttonStyle(.press)
        }
        .onChange(of: photo) { _, item in
            guard let item else { return }
            photo = nil
            reading = true
            Task {
                defer { reading = false }
                guard let data = try? await item.loadTransferable(type: Data.self), let image = UIImage(data: data), let cg = image.cgImage else { return }
                let found = await TimetableReader.read(cg, orientation: HomeworkEntryCard.orientation(image.imageOrientation))
                readFailed = found.isEmpty
                if !found.isEmpty { store.update { table in for (key, value) in found { table.cells[key] = value } } }
            }
        }
        // 子頁打開的 sheet 拿不到 App 最上層 .environment 給的資料（會當掉），要自己帶進去
        .sheet(item: $editingCell) { cell in SubjectSheet(day: cell.day, period: cell.period).environment(store) }
        .sheet(item: Binding(get: { editingTime.map { PeriodRef(period: $0) } }, set: { editingTime = $0?.period })) { ref in
            PeriodTimeSheet(period: ref.period).environment(store)
        }
    }

    private var photoLabel: some View {
        HStack(spacing: 14) {
            Image(systemName: "photo.fill").font(.app(.body)).foregroundStyle(Color.brand).frame(width: 24)
            Text(L("從課表照片填", "Fill from a Photo")).font(.app(.headline)).foregroundStyle(Color.brand)
            Spacer(minLength: 0)
            if reading { ProgressView() }
        }
        .sectionRow().contentShape(.rect)
    }

    struct PeriodRef: Identifiable { let period: Int; var id: Int { period } }

    private func timeText(_ period: Int) -> String {
        guard let start = store.table.starts[period], let end = store.table.ends[period] else { return L("沒填", "Not set") }
        return "\(start)–\(end)"
    }

    private var grid: some View {
        let today = Timetable.weekday(of: .now)
        return VStack(spacing: 6) {
            HStack(spacing: 6) {
                Text("").frame(width: 22)
                ForEach(Array(Timetable.days), id: \.self) { day in
                    Text(L("週" + "一二三四五".map(String.init)[day - 1], ["Mon", "Tue", "Wed", "Thu", "Fri"][day - 1]))
                        .font(.app(.caption, .bold))
                        .foregroundStyle(day == today ? Color.brand : Color.inkSecondary)
                        .frame(maxWidth: .infinity)
                }
            }
            ForEach(1...store.table.periods, id: \.self) { period in
                HStack(spacing: 6) {
                    Text("\(period)").font(.app(.caption, .bold)).foregroundStyle(Color.inkSecondary).frame(width: 22)
                    ForEach(Array(Timetable.days), id: \.self) { day in
                        let name = store.table.subject(day, period)
                        Button { editingCell = CellRef(day: day, period: period) } label: {
                            Text(name.isEmpty ? " " : name)
                                .font(.app(.footnote, .semibold))
                                .foregroundStyle(Color.ink)
                                .lineLimit(2).minimumScaleFactor(0.7)
                                .multilineTextAlignment(.center)
                                .frame(maxWidth: .infinity, minHeight: 44)
                                .background(name.isEmpty ? Color.clear : Color.brand.opacity(0.12), in: .rect(cornerRadius: 8, style: .continuous))
                                .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(Color.inkOutline.opacity(name.isEmpty ? 0.35 : 0.8), lineWidth: 1))
                                .contentShape(.rect)
                        }
                        .buttonStyle(.press)
                        .accessibilityLabel(L("週" + "一二三四五".map(String.init)[day - 1] + "第 \(period) 節 " + (name.isEmpty ? "空堂" : name), "Day \(day) period \(period) \(name)"))
                    }
                }
            }
        }
    }
}

/// 填一格的科目：可以直接打，也可以點常見科目
private struct SubjectSheet: View {
    @Environment(TimetableStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    let day: Int, period: Int
    @State private var text = ""
    @FocusState private var typing: Bool

    private static let common = ["國文", "英文", "數學", "物理", "化學", "生物", "地科", "歷史", "地理", "公民", "體育", "音樂", "美術",
                                 "資訊", "生活科技", "家政", "健康", "國防", "輔導", "班會", "彈性學習", "多元選修", "自主學習", "團體活動"]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Ink.gap) {
                HStack {
                    CircleButton(icon: "xmark", label: L("取消", "Cancel")) { dismiss() }
                    Spacer()
                    CircleButton(icon: "checkmark", label: L("儲存", "Save")) { save(text) }
                }
                Text(L("週" + "一二三四五".map(String.init)[day - 1] + " 第 \(period) 節", "Day \(day), Period \(period)"))
                    .font(.app(.largeTitle, .bold)).foregroundStyle(Color.ink)
                SectionBox {
                    TextField(L("科目（空白就是空堂）", "Subject (blank for free)"), text: $text).focused($typing).font(.app(.body)).sectionRow()
                }
                FlowLayout(spacing: 8, lineSpacing: 8) {
                    ForEach(Self.common, id: \.self) { name in
                        Button(name) { save(name) }.buttonStyle(PillButtonStyle(compact: true))
                    }
                }
            }
            .padding(.horizontal, Ink.page).padding(.top, 16).padding(.bottom, 28)
        }
        .background { PaperPage() }
        .presentationDetents([.large])
        .onAppear { text = store.table.subject(day, period) }
    }

    private func save(_ name: String) {
        store.update { $0.set(day, period, name) }
        dismiss()
    }
}

private struct PeriodTimeSheet: View {
    @Environment(TimetableStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    let period: Int
    @State private var start = Date.now
    @State private var end = Date.now

    var body: some View {
        VStack(alignment: .leading, spacing: Ink.gap) {
            HStack {
                CircleButton(icon: "xmark", label: L("取消", "Cancel")) { dismiss() }
                Spacer()
                CircleButton(icon: "checkmark", label: L("儲存", "Save")) {
                    store.update { $0.starts[period] = text(start); $0.ends[period] = text(end) }
                    dismiss()
                }
            }
            Text(L("第 \(period) 節", "Period \(period)")).font(.app(.largeTitle, .bold)).foregroundStyle(Color.ink)
            SectionBox {
                AppDateRow(title: L("上課", "Starts"), date: $start, time: true).sectionRow()
                Divider()
                AppDateRow(title: L("下課", "Ends"), date: $end, time: true).sectionRow()
            }
            if store.table.starts[period] != nil {
                Button(L("清除這節的時間", "Clear")) {
                    store.update { $0.starts[period] = nil; $0.ends[period] = nil }
                    dismiss()
                }
                .buttonStyle(PillButtonStyle())
            }
            Spacer()
        }
        .padding(.horizontal, Ink.page).padding(.top, 16)
        .background { PaperPage() }
        .presentationDetents([.medium])
        .calmSheet()
        .onAppear {
            start = date(store.table.starts[period]) ?? date(guess(period, end: false))!
            end = date(store.table.ends[period]) ?? date(guess(period, end: true))!
        }
    }

    /// 還沒填時，從上一節的下課時間往後推一節課，只是讓轉盤停在附近，存了才算數
    private func guess(_ period: Int, end: Bool) -> String {
        let previous = Timetable.minutes(store.table.ends[period - 1]) ?? (8 * 60)
        let minute = previous + 10 + (end ? 50 : 0)
        return String(format: "%02d:%02d", minute / 60, minute % 60)
    }

    private func date(_ text: String?) -> Date? {
        guard let minutes = Timetable.minutes(text) else { return nil }
        return NoticeDates.taipei.date(bySettingHour: minutes / 60, minute: minutes % 60, second: 0, of: .now)
    }

    private func text(_ date: Date) -> String {
        let parts = NoticeDates.taipei.dateComponents([.hour, .minute], from: date)
        return String(format: "%02d:%02d", parts.hour!, parts.minute!)
    }
}

// MARK: - 學習歷程

private struct PortfolioPage: View {
    @Environment(SchoolCalendarStore.self) private var calendar
    @Environment(PortfolioStore.self) private var store
    @State private var adding = false
    @State private var denied = false
    private var grade: Int? { GradeSetting.shared.grade }

    var body: some View {
        let items = store.deadlines(calendar: calendar.portfolioEvents(for: grade))
        SectionBox(footer: L("學校行事曆上寫到的學習歷程截止日會自己列進來（依年級）；沒寫到的可以自己加。", "Deadlines from the school calendar, plus your own.")) {
            GradePickerRow()
        }
        SectionBox(footer: denied ? L("要先在「設定」App 裡允許校板傳送通知。", "Allow notifications for BanGo in Settings first.")
                                  : L("截止前一天晚上 8 點提醒。", "Reminds you at 8 PM the day before.")) {
            Toggle(L("截止前提醒我", "Remind Me"), isOn: Binding(get: { store.remind }, set: { on in
                Task { denied = !(await store.setRemind(on)) }
            }))
            .font(.app(.body)).tint(Color.brand).sectionRow()
        }
        SectionBox(header: L("接下來的截止日", "Coming Up"), verticalPadding: 6) {
            if items.isEmpty {
                Text(L("沒有快到的截止日", "Nothing coming up")).font(.app(.body)).foregroundStyle(Color.inkSecondary).sectionRow()
            }
            ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                if index > 0 { Divider() }
                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(item.title).font(.app(.headline)).foregroundStyle(Color.ink)
                        Text(left(item)).font(.app(.footnote, .semibold))
                            .foregroundStyle(HomeworkDay.offset(item.due) <= 3 ? Color.urgent : Color.inkSecondary)
                    }
                    Spacer(minLength: 0)
                    if store.isOwn(item) {
                        Button { store.delete(item) } label: {
                            Image(systemName: "xmark").font(.app(.subheadline, .semibold)).foregroundStyle(Color.inkSecondary).frame(width: 36, height: 36)
                        }
                        .buttonStyle(.press)
                        .accessibilityLabel(L("刪除", "Delete"))
                    }
                }
                .padding(.vertical, 10)
            }
        }
        SectionBox {
            Button { adding = true } label: {
                HStack(spacing: 14) {
                    Image(systemName: "plus.circle.fill").font(.app(.body)).foregroundStyle(Color.brand).frame(width: 24)
                    Text(L("自己加一個截止日", "Add a Deadline")).font(.app(.headline)).foregroundStyle(Color.brand)
                    Spacer(minLength: 0)
                }
                .sectionRow().contentShape(.rect)
            }
            .buttonStyle(.press)
        }
        .sheet(isPresented: $adding) { PortfolioEditor().environment(store) }  // 子頁的 sheet 要自己帶資料，見課表頁
    }

    private func left(_ item: PortfolioDeadline) -> String {
        let days = HomeworkDay.offset(item.due)
        let when = days == 0 ? L("今天截止", "Due today") : days == 1 ? L("明天截止", "Due tomorrow") : L("還有 \(days) 天", "In \(days) days")
        return "\(DayText.short(item.due)) · \(when)"
    }
}

private struct PortfolioEditor: View {
    @Environment(PortfolioStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var item = PortfolioDeadline(title: "", due: HomeworkDay.adding(7))

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Ink.gap) {
                HStack {
                    CircleButton(icon: "xmark", label: L("取消", "Cancel")) { dismiss() }
                    Spacer()
                    if !item.title.trimmingCharacters(in: .whitespaces).isEmpty {
                        CircleButton(icon: "checkmark", label: L("儲存", "Save")) { store.add(item); dismiss() }
                    }
                }
                Text(L("加截止日", "Add Deadline")).font(.app(.largeTitle, .bold)).foregroundStyle(Color.ink)
                SectionBox {
                    TextField(L("例如：多元表現上傳", "e.g. Upload activities"), text: $item.title).font(.app(.body)).sectionRow()
                }
                SectionBox {
                    AppDateRow(title: L("哪一天截止", "Due"), date: Binding(get: { HomeworkDay.date(item.due) ?? .now }, set: { item.due = HomeworkDay.key($0) }),
                               earliest: Date.now).sectionRow()
                }
            }
            .padding(.horizontal, Ink.page).padding(.top, 16).padding(.bottom, 28)
        }
        .background { PaperPage() }
    }
}

// MARK: - 讀課表照片

/// 找出表頭的「一二三四五」（或「星期一」「週一」）和左邊的節次，其他字依位置放進最近的那一格
enum TimetableReader {
    static func read(_ image: CGImage, orientation: CGImagePropertyOrientation) async -> [String: String] {
        let boxes = await Task.detached { () -> [(String, CGRect)] in
            let request = VNRecognizeTextRequest()
            request.recognitionLanguages = ["zh-Hant", "en-US"]
            request.recognitionLevel = .accurate
            try? VNImageRequestHandler(cgImage: image, orientation: orientation).perform([request])
            return (request.results ?? []).compactMap { result in
                result.topCandidates(1).first.map { ($0.string.trimmingCharacters(in: .whitespaces), result.boundingBox) }
            }
        }.value
        return place(boxes)
    }

    /// 方框是 Vision 的座標（左下角是 0，往上是正）。
    /// 表頭的星期、左邊的節次常常只讀到幾個：讀到兩個以上就照間距推出其他欄、列的位置
    static func place(_ boxes: [(String, CGRect)]) -> [String: String] {
        let dayNames = ["一", "二", "三", "四", "五"]
        func dayCore(_ text: String) -> String {
            text.replacing("星期", with: "").replacing("禮拜", with: "").replacing("週", with: "").replacing("周", with: "")
        }
        var dayX: [Int: CGFloat] = [:]
        var headerY: CGFloat = 1
        for (text, box) in boxes {
            if let index = dayNames.firstIndex(of: dayCore(text)) {
                dayX[index + 1] = box.midX
                headerY = min(headerY, box.minY)
            }
        }
        guard let columns = fill(dayX, 1...5, rising: true) else { return [:] }
        let columnGap = abs(columns[2]! - columns[1]!)
        let leftEdge = columns[1]! - columnGap / 2

        let periodNames = ["一", "二", "三", "四", "五", "六", "七", "八", "九"]
        var periodY: [Int: CGFloat] = [:]
        for (text, box) in boxes where box.midY < headerY && box.midX < leftEdge {
            let core = text.replacing("第", with: "").replacing("節", with: "").trimmingCharacters(in: .whitespaces)
            if let number = Int(core), (1...9).contains(number) { periodY[number] = box.midY }
            else if let index = periodNames.firstIndex(of: core) { periodY[index + 1] = box.midY }
        }
        let cellBoxes = boxes.filter { $0.1.midY < headerY && $0.1.midX > leftEdge && $0.1.width < columnGap * 1.5 }
        let last = max(periodY.keys.max() ?? 0, 7)
        var rows = fill(periodY, 1...min(last, 9), rising: false)
        if rows == nil {
            // 節次一個都沒讀到：把格子裡的字依高度分成一列一列，由上往下算第 1、2…節
            var levels: [CGFloat] = []
            for y in cellBoxes.map(\.1.midY).sorted(by: >) where levels.last.map({ $0 - y > 0.015 }) ?? true { levels.append(y) }
            // 表格下面的別的字（離最後一列特別遠）不算
            let gaps = zip(levels, levels.dropFirst()).map { $0 - $1 }
            if let median = gaps.sorted().dropFirst(gaps.count / 2).first, let cut = gaps.firstIndex(where: { $0 > median * 1.8 }) {
                levels = Array(levels.prefix(cut + 1))
            }
            guard levels.count >= 3 else { return [:] }
            rows = Dictionary(uniqueKeysWithValues: levels.prefix(9).enumerated().map { ($0.offset + 1, $0.element) })
        }
        guard let rows, rows.count >= 2 else { return [:] }
        let sortedY = rows.values.sorted()
        let rowGap = zip(sortedY.dropFirst(), sortedY).map { $0 - $1 }.min() ?? 0.05

        var cells: [String: String] = [:]
        for (text, box) in cellBoxes {
            guard let day = columns.min(by: { abs($0.value - box.midX) < abs($1.value - box.midX) }),
                  abs(day.value - box.midX) < columnGap * 0.5,
                  let period = rows.min(by: { abs($0.value - box.midY) < abs($1.value - box.midY) }),
                  abs(period.value - box.midY) < rowGap * 0.5 else { continue }
            let key = "\(day.key)-\(period.key)"
            cells[key] = [cells[key], text].compactMap { $0 }.joined(separator: " ")
        }
        return cells
    }

    /// 讀到的幾個位置（第幾個 → 座標）照直線補滿整個範圍；少於兩個就沒辦法。
    /// 不在線上的先拿掉（例如表格下面別處也寫了「第 1 節」）
    /// rising：越後面的座標越大（星期往右）；節次往下，座標越小
    private static func fill(_ found: [Int: CGFloat], _ range: ClosedRange<Int>, rising: Bool) -> [Int: CGFloat]? {
        // 每兩個點連一條線，看哪條線上的點最多，只留那些點
        var known: [Int: CGFloat] = [:]
        let points = found.sorted { $0.key < $1.key }
        for (i, a) in points.enumerated() {
            for b in points[(i + 1)...] {
                let slope = (b.value - a.value) / CGFloat(b.key - a.key)
                guard rising ? slope > 0.005 : slope < -0.005 else { continue }
                let inliers = found.filter { abs(a.value + slope * CGFloat($0.key - a.key) - $0.value) < 0.015 }
                if inliers.count > known.count { known = inliers }
            }
        }
        guard let line = fit(known) else { return nil }
        return Dictionary(uniqueKeysWithValues: range.map { ($0, line($0)) })
    }

    private static func fit(_ known: [Int: CGFloat]) -> ((Int) -> CGFloat)? {
        guard known.count >= 2 else { return nil }
        let n = CGFloat(known.count)
        let meanI = known.keys.map { CGFloat($0) }.reduce(0, +) / n
        let meanV = known.values.reduce(0, +) / n
        let slope = known.map { (CGFloat($0.key) - meanI) * ($0.value - meanV) }.reduce(0, +)
            / known.keys.map { pow(CGFloat($0) - meanI, 2) }.reduce(0, +)
        guard slope.isFinite, abs(slope) > 0.005 else { return nil }
        return { meanV + slope * (CGFloat($0) - meanI) }
    }
}
