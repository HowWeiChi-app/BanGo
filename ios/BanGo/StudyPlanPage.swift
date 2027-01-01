// 讀書計畫的頁面：還沒排就引導去設定；排好了列出每天要讀的，打勾記錄。邏輯在 StudyPlan.swift。

import SwiftUI

struct StudyPlanPage: View {
    @Environment(StudyPlanStore.self) private var store
    @Environment(SchoolCalendarStore.self) private var calendar
    @Environment(TimetableStore.self) private var timetable
    @State private var editing: StudyPlan?
    @State private var confirmClear = false
    private var today: String { HomeworkDay.key(.now) }

    var body: some View {
        // sheet 掛在真的容器上（掛在 EmptyView 上可能打不開）
        VStack(alignment: .leading, spacing: Ink.gap) { content }
            // 子頁的 sheet 拿不到 App 最上層給的資料（會當掉），自己帶進去
            .sheet(item: $editing) { setup in StudySetupSheet(setup: setup).environment(store).environment(calendar).environment(timetable) }
            .appAlert(L("刪掉這份讀書計畫？", "Delete this plan?"), message: L("打過的勾也會一起刪掉。", "Checked items are deleted too."),
                      isPresented: $confirmClear) {
                Button(L("刪掉", "Delete"), role: .destructive) { store.clear() }
                Button(L("取消", "Cancel"), role: .cancel) {}
            }
    }

    @ViewBuilder
    private var content: some View {
        if let subject = store.working {
            SectionBox {
                HStack(spacing: 12) {
                    ProgressView().tint(Color.brand)
                    Text(L("AI 正在寫\(subject)的部分…", "Writing \(subject)…")).font(.app(.body)).foregroundStyle(Color.ink)
                    Spacer(minLength: 0)
                }
                .sectionRow()
            }
        } else if let plan = store.plan {
            planView(plan)
        } else {
            SectionBox(footer: L("選考試、要考的科目和每天能讀多久，會排出考前每天讀什麼。有 Apple Intelligence 的手機會依你寫的範圍寫出具體要做的事，資料不會離開手機。",
                                 "Pick an exam, subjects and daily time to get a day-by-day plan.")) {
                actionRow(L("開始排讀書計畫", "Make a Plan"), "sparkles") { editing = StudySetupSheet.blank }
            }
        }
    }

    @ViewBuilder
    private func planView(_ plan: StudyPlan) -> some View {
        let left = HomeworkDay.offset(plan.examDay)
        SectionBox(footer: footer(plan)) {
            VStack(alignment: .leading, spacing: 4) {
                Text(plan.exam).font(.app(.title2, .bold)).foregroundStyle(Color.ink)
                Text(DayText.short(plan.examDay) + " · " + (left > 0 ? L("還有 \(left) 天", "In \(left) days") : left == 0 ? L("今天考試，加油！", "Today!") : L("考完了", "Done")))
                    .font(.app(.subheadline, .semibold)).foregroundStyle(left <= 3 ? Color.urgent : Color.inkSecondary)
                let done = plan.tasks.filter(\.done).count
                ProgressView(value: Double(done), total: Double(max(plan.tasks.count, 1))).tint(Color.brand).padding(.top, 6)
                Text(L("完成 \(done) / \(plan.tasks.count) 項", "\(done) of \(plan.tasks.count) done")).font(.app(.footnote)).foregroundStyle(Color.inkSecondary)
            }
            .padding(.vertical, 12)
        }
        let missed = plan.tasks.filter { !$0.done && $0.day < today }.count
        if missed > 0 && left > 0 {
            SectionBox(footer: L("沒讀完的不用補在同一天，重新排會從今天開始平均分到剩下的日子，做完的會留著。", "Replanning spreads the rest from today and keeps what you finished.")) {
                actionRow(L("有 \(missed) 項沒讀到，重新排", "\(missed) missed — Replan"), "arrow.triangle.2.circlepath") {
                    Task { await store.make(plan, keepDone: true) }
                }
            }
        }
        ForEach(plan.days.filter { $0 >= today || plan.tasks(on: $0).contains { !$0.done } }, id: \.self) { day in
            SectionBox(header: dayTitle(day), verticalPadding: 6) {
                let tasks = plan.tasks(on: day)
                ForEach(Array(tasks.enumerated()), id: \.element.id) { index, task in
                    if index > 0 { Divider() }
                    taskRow(task)
                }
            }
        }
        SectionBox(verticalPadding: 6) {
            actionRow(L("改設定、重新排", "Edit and Replan"), "slider.horizontal.3") { editing = plan }
            RowDivider(inset: 42)
            actionRow(L("刪掉這份計畫", "Delete Plan"), "trash", tint: Color.urgent) { confirmClear = true }
        }
    }

    private func footer(_ plan: StudyPlan) -> String {
        var parts: [String] = []
        if let note = store.note { parts.append(note) }
        parts.append(plan.byAI ? L("每一項要做的事是手機上的 Apple Intelligence 依範圍寫的，可能不完全準，照老師說的為主。",
                                   "Tasks written by on-device Apple Intelligence; check against your teacher's scope.")
                               : L("每一項是基本排法：先讀課本、再寫題目、最後訂正複習，考前一天總複習。", "Basic plan: read, practise, review."))
        let missing = StudyPlanner.missing(plan)
        if !missing.isEmpty { parts.append(L("天數太少，\(missing.joined(separator: "、")) 沒排到，可以把每天時間調多一點。", "Not enough days for: \(missing.joined(separator: ", ")).")) }
        return parts.joined(separator: "\n")
    }

    private func dayTitle(_ day: String) -> String {
        let n = HomeworkDay.offset(day)
        let word = n == 0 ? L("今天 ", "Today ") : n == 1 ? L("明天 ", "Tomorrow ") : n < 0 ? L("沒讀到 ", "Missed ") : ""
        return word + DayText.short(day)
    }

    private func taskRow(_ task: StudyTask) -> some View {
        Button { store.toggle(task) } label: {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: task.done ? "checkmark.circle.fill" : "circle")
                    .font(.app(.title3)).foregroundStyle(task.done ? Color.brand : Color.inkTertiary)
                VStack(alignment: .leading, spacing: 3) {
                    Text(task.subject).font(.app(.headline)).foregroundStyle(Color.ink).strikethrough(task.done)
                    Text(task.task).font(.app(.subheadline)).foregroundStyle(Color.inkSecondary).fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
                Text(L("\(task.minutes) 分", "\(task.minutes)m")).font(.app(.footnote, .semibold)).foregroundStyle(Color.inkSecondary)
            }
            .padding(.vertical, 10)
            .contentShape(.rect)
        }
        .buttonStyle(.press)
        .accessibilityAddTraits(task.done ? .isSelected : [])
        .tickFeedback(task.done)
    }

    private func actionRow(_ title: String, _ icon: String, tint: Color? = nil, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 14) {
                Image(systemName: icon).font(.app(.body)).foregroundStyle(tint ?? Color.brand).frame(width: 24)
                Text(title).font(.app(.headline)).foregroundStyle(tint ?? Color.brand)
                Spacer(minLength: 0)
            }
            .sectionRow().contentShape(.rect)
        }
        .buttonStyle(.press)
    }
}

extension StudyPlan: Identifiable {
    var id: String { exam + examDay }
}

// MARK: - 設定

struct StudySetupSheet: View {
    @Environment(StudyPlanStore.self) private var store
    @Environment(SchoolCalendarStore.self) private var calendar
    @Environment(TimetableStore.self) private var timetable
    @Environment(\.dismiss) private var dismiss
    @State var setup: StudyPlan

    static var blank: StudyPlan { StudyPlan(exam: "", examDay: HomeworkDay.adding(14), subjects: [], minutesPerDay: 90) }
    private static let academic = ["國文", "英文", "數學", "物理", "化學", "生物", "地科", "歷史", "地理", "公民"]
    /// 課表上不用準備考試的
    private static let notExam: Set<String> = ["體育", "班會", "週會", "彈性學習", "自主學習", "團體活動", "社團", "輔導", "國防", "健康", "音樂", "美術", "家政", "生活科技", "資訊", "多元選修"]

    private var exams: [SchoolEvent] {
        calendar.upcoming(for: GradeSetting.shared.grade).filter { $0.kind == "exam" && HomeworkDay.offset($0.date) > 0 }
    }

    private var choices: [String] {
        var out: [String] = []
        for day in Timetable.days { for name in timetable.table.subjects(on: day) where !Self.notExam.contains(name) && !out.contains(name) { out.append(name) } }
        for name in Self.academic + setup.subjects where !out.contains(name) { out.append(name) }
        return out
    }

    private var ready: Bool {
        !setup.exam.trimmingCharacters(in: .whitespaces).isEmpty && !setup.subjects.isEmpty && HomeworkDay.offset(setup.examDay) > 0
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Ink.gap) {
                HStack {
                    CircleButton(icon: "xmark", label: L("取消", "Cancel")) { dismiss() }
                    Spacer()
                    if ready {
                        CircleButton(icon: "checkmark", label: L("排行程", "Plan")) {
                            let chosen = setup
                            dismiss()
                            Task { await store.make(chosen, keepDone: store.plan?.id == chosen.id) }
                        }
                    }
                }
                Text(L("讀書計畫", "Study Plan")).font(.app(.largeTitle, .bold)).foregroundStyle(Color.ink)

                if !exams.isEmpty {
                    SectionBox(header: L("行事曆上的考試", "Exams on the Calendar"), verticalPadding: 6) {
                        ForEach(Array(exams.prefix(4).enumerated()), id: \.element.id) { index, event in
                            if index > 0 { Divider() }
                            Button { setup.exam = event.title; setup.examDay = event.date } label: {
                                HStack {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(event.title).font(.app(.headline)).foregroundStyle(Color.ink)
                                        Text(DayText.range(event)).font(.app(.footnote, .semibold)).foregroundStyle(Color.inkSecondary)
                                    }
                                    Spacer(minLength: 0)
                                    if setup.exam == event.title && setup.examDay == event.date {
                                        Image(systemName: "checkmark").font(.app(.headline)).foregroundStyle(Color.brand)
                                    }
                                }
                                .padding(.vertical, 10).contentShape(.rect)
                            }
                            .buttonStyle(.press)
                        }
                    }
                }
                SectionBox(header: exams.isEmpty ? L("考試", "Exam") : L("或自己填", "Or Type One"), verticalPadding: 12) {
                    TextField(L("考試名稱，例如：第二次期中考", "Exam name"), text: $setup.exam).font(.app(.body))
                    Divider().padding(.vertical, 8)
                    AppDateRow(title: L("考試第一天", "First day"), date: Binding(get: { HomeworkDay.date(setup.examDay) ?? .now },
                                                                              set: { setup.examDay = HomeworkDay.key($0) }),
                               earliest: HomeworkDay.date(HomeworkDay.adding(1)) ?? .now)
                }

                SectionBox(header: L("要考的科目", "Subjects"), footer: L("點一下選、再點一下取消。", "Tap to select.")) {
                    FlowLayout(spacing: 8, lineSpacing: 8) {
                        ForEach(choices, id: \.self) { name in
                            let on = setup.subjects.contains(name)
                            Button(name) {
                                if on { setup.subjects.removeAll { $0 == name }; setup.weak.removeAll { $0 == name } }
                                else { setup.subjects.append(name) }
                            }
                            .buttonStyle(PillButtonStyle(prominent: on, compact: true))
                            .accessibilityAddTraits(on ? .isSelected : [])
                        }
                    }
                    .padding(.vertical, 12)
                }

                if !setup.subjects.isEmpty {
                    SectionBox(header: L("範圍（選填，AI 會照這個分配）", "Scope (optional)"),
                               footer: L("星星是比較弱的科目，會多排一些。", "Starred subjects get more time."), verticalPadding: 6) {
                        ForEach(Array(setup.subjects.enumerated()), id: \.element) { index, name in
                            if index > 0 { Divider() }
                            HStack(spacing: 10) {
                                Text(name).font(.app(.headline)).foregroundStyle(Color.ink).frame(width: 64, alignment: .leading)
                                TextField(L("例如 第 2-1～3-2 章", "e.g. Ch. 2–3"), text: Binding(get: { setup.ranges[name] ?? "" },
                                                                                            set: { setup.ranges[name] = $0 }))
                                    .font(.app(.body))
                                let weak = setup.weak.contains(name)
                                Button { if weak { setup.weak.removeAll { $0 == name } } else { setup.weak.append(name) } } label: {
                                    Image(systemName: weak ? "star.fill" : "star").font(.app(.body)).foregroundStyle(weak ? Color.brand : Color.inkTertiary)
                                        .frame(width: 36, height: 36)
                                }
                                .buttonStyle(.press)
                                .accessibilityLabel(L("比較弱", "Weak subject"))
                                .accessibilityAddTraits(weak ? .isSelected : [])
                            }
                            .padding(.vertical, 6)
                        }
                    }
                }

                SectionBox(header: L("每天能讀多久", "Time per Day"), verticalPadding: 16) {
                    NumberStepper(value: $setup.minutesPerDay, range: 30...300, step: 15, text: { _ in minutesText },
                                  unit: L("每天", "per day"))
                }
            }
            .padding(.horizontal, Ink.page).padding(.top, 16).padding(.bottom, 28)
        }
        .background { PaperPage() }
        .presentationDetents([.large])
    }

    private var minutesText: String {
        let h = setup.minutesPerDay / 60, m = setup.minutesPerDay % 60
        return h == 0 ? L("\(m) 分鐘", "\(m) min") : m == 0 ? L("\(h) 小時", "\(h) h") : L("\(h) 小時 \(m) 分", "\(h) h \(m) min")
    }
}
