// 「我的」分頁：自己的紀錄，版面照捲字的「我的」：
//   - 最上面連續天數（有完成作業或讀書計畫的日子）
//   - 統計：今天完成、待交作業、讀書計畫進度、總共完成
//   - 近 5 週的日曆，格子越深那天完成越多，點一格看那天完成幾項
//   - 接下來的考試、放假（照年級）
// 設定在右上角，打開是一張 sheet（SettingsView.swift）。

import SwiftUI

struct ProfileView: View {
    @Environment(NoticeStore.self) private var store
    @Environment(Router.self) private var router
    @Environment(ClassroomStore.self) private var classroom
    @Environment(HomeworkStore.self) private var homework
    @Environment(SchoolCalendarStore.self) private var calendar
    @Environment(TimetableStore.self) private var timetable
    @Environment(StudyPlanStore.self) private var study
    @Environment(PortfolioStore.self) private var portfolio
    @State private var scroller = ListScroller()
    @State private var showSettings = false
    @State private var replay = false
    @State private var selectedDay: String?
    private var log: ActivityLog { ActivityLog.shared }

    var body: some View {
        let today = HomeworkDay.key(.now)
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Ink.gap) {
                    SectionBox(verticalPadding: 14) { streakCard(today) }
                    SectionBox(header: L("統計", "Stats")) {
                        VStack(spacing: 0) {
                            statRow(L("今天完成", "Done Today"), "\(log.count(on: today))", "checklist")
                            RowDivider(inset: 38)
                            statRow(L("待交作業", "Homework Due"), "\(homework.open.count)", "tray.full")
                            RowDivider(inset: 38)
                            statRow(L("讀書計畫", "Study Plan"), planText, "list.bullet.clipboard")
                            RowDivider(inset: 38)
                            statRow(L("總共完成", "Done in Total"), "\(log.total)", "crown")
                        }
                    }
                    SectionBox(verticalPadding: 14) { calendarCard(today) }
                    upcoming(today)
                }
                .pageContent()
                .background(ScrollViewFinder(scroller: scroller))
            }
            .inkPage(scroller, tab: .settings)
            .navigationTitle(L("我的", "Me"))
        }
        .inkBar { EmptyView() } trailing: {
            CircleButton(icon: "slider.horizontal.3", label: L("設定", "Settings")) { showSettings = true }
        }
        // 重做初始設定：sheet 關完才打開，不然初始設定會被 sheet 蓋住
        .sheet(isPresented: $showSettings, onDismiss: {
            if replay { replay = false; withAnimation { AppSettings.shared.onboarded = false } }
        }) {
            SettingsSheet(onReplay: { replay = true })
                // sheet 拿不到外面的環境（從 PageStack 打開的頁面也一樣），要明確帶進去
                .environment(store)
                .environment(classroom)
                .environment(homework)
                .environment(calendar)
                .environment(timetable)
                .environment(study)
                .environment(portfolio)
        }
        #if DEBUG
        .task { if ProcessInfo.processInfo.environment["BANGO_SETTINGS"] != nil { showSettings = true } }
        #endif
    }

    // MARK: 連續天數

    private func streakCard(_ today: String) -> some View {
        let streak = log.streak(today: today), done = log.count(on: today)
        return HStack(spacing: 16) {
            Image(systemName: "flame.fill").font(.app(size: 40))
                .foregroundStyle(Color.brand)
                .symbolEffect(.bounce, value: streak)
                .frame(width: 64, height: 64)
                .background(Color.brand.opacity(0.12))
                .outlinedHardShadow(radius: 16, fill: .cardFill)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Text("\(streak)").font(.app(size: 40, .bold)).contentTransition(.numericText())
                    Text(L("天連續完成", streak == 1 ? "day in a row" : "days in a row")).font(.app(.headline))
                }
                .foregroundStyle(Color.ink)
                Text(done > 0 ? L("今天完成了 \(done) 項。", "\(done) done today.")
                              : L("今天還沒完成，請維持連續紀錄。", "Nothing done yet today. Keep the streak going."))
                    .font(.app(.subheadline)).foregroundStyle(Color.inkSecondary)
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .combine)
    }

    private var planText: String {
        guard let plan = study.plan, !plan.tasks.isEmpty else { return L("還沒排", "None") }
        return "\(plan.tasks.filter(\.done).count)/\(plan.tasks.count)"
    }

    private func statRow(_ title: String, _ value: String, _ icon: String) -> some View {
        HStack(spacing: 14) {
            Image(systemName: icon).foregroundStyle(Color.brand).frame(width: 24).accessibilityHidden(true)
            Text(title).foregroundStyle(Color.ink)
            Spacer()
            Text(value).font(.app(.body, .semibold)).monospacedDigit().foregroundStyle(Color.inkSecondary).contentTransition(.numericText())
        }
        .font(.app(.body))
        .sectionRow()
        .accessibilityElement(children: .combine)
    }

    // MARK: 日曆（照捲字的學習日曆：近 5 週，週一開始）

    private func calendarCard(_ today: String) -> some View {
        let cal = NoticeDates.taipei
        let now = HomeworkDay.date(today) ?? .now
        let back = (cal.component(.weekday, from: now) + 5) % 7  // 這週一往前幾天
        let first = cal.date(byAdding: .day, value: -back - 28, to: now)!
        let days = (0..<35).map { HomeworkDay.key(cal.date(byAdding: .day, value: $0, to: first)!) }
        let counts = days.map { log.count(on: $0) }
        let top = max(1, counts.max() ?? 1)
        let chosen = selectedDay ?? today
        return VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(L("完成日曆", "Calendar")).font(.app(.headline, .bold)).foregroundStyle(Color.ink)
                Spacer()
                Text(L("近 5 週・\(counts.filter { $0 > 0 }.count) 天有完成", "Last 5 weeks · \(counts.filter { $0 > 0 }.count) active days"))
                    .font(.app(.caption, .semibold)).foregroundStyle(Color.inkSecondary)
            }
            VStack(spacing: 6) {
                HStack(spacing: 6) {
                    ForEach(Array(L("一二三四五六日", "MTWTFSS")).map(String.init).enumerated().map { $0 }, id: \.offset) {
                        Text($0.element).font(.app(.caption2, .bold)).foregroundStyle(Color.inkSecondary).frame(maxWidth: .infinity)
                    }
                }
                ForEach(0..<5, id: \.self) { week in
                    HStack(spacing: 6) {
                        ForEach(0..<7, id: \.self) { weekday in
                            let k = week * 7 + weekday, day = days[k], n = counts[k], future = day > today
                            Button { selectedDay = day } label: {
                                RoundedRectangle(cornerRadius: 8, style: .continuous)
                                    .fill(future ? Color.clear : n == 0 ? Color.secondary.opacity(0.10) : Color.brand.opacity(0.25 + 0.75 * Double(n) / Double(top)))
                                    .aspectRatio(1, contentMode: .fit)
                                    .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous)
                                        .strokeBorder(day == chosen ? Color.primary : (future ? Color.secondary.opacity(0.25) : .clear), lineWidth: 1.5))
                                    .overlay {
                                        Text(L("\(Int(day.suffix(2)) ?? 0)日", "\(Int(day.suffix(2)) ?? 0)")).font(.app(size: 10, .semibold))
                                            .foregroundStyle(n > 0 && Double(n) / Double(top) > 0.4 ? Color.onBrand : Color.secondary)
                                    }
                            }
                            .buttonStyle(.press)
                            .disabled(future)
                            .frame(maxWidth: .infinity)
                            .accessibilityLabel("\(dayTitle(day))，\(n == 0 ? L("沒有完成", "nothing done") : L("完成 \(n) 項", "\(n) done"))")
                            .accessibilityAddTraits(day == chosen ? .isSelected : [])
                        }
                    }
                }
            }
            HStack {
                Text(dayTitle(chosen)).foregroundStyle(Color.ink)
                Spacer()
                Text(L("完成 \(log.count(on: chosen)) 項", "\(log.count(on: chosen)) done")).fontWeight(.bold).foregroundStyle(Color.ink)
            }
            .font(.app(.subheadline))
        }
    }

    private func dayTitle(_ day: String) -> String {
        guard let date = HomeworkDay.date(day) else { return day }
        var style = Date.FormatStyle.dateTime.month().day().weekday()
        style.timeZone = NoticeDates.taipei.timeZone
        return date.formatted(style.locale(Locale(identifier: AppSettings.shared.isEnglish ? "en" : "zh-Hant")))
    }

    // MARK: 接下來

    @ViewBuilder private func upcoming(_ today: String) -> some View {
        let events = calendar.upcoming(for: GradeSetting.shared.grade, from: today).filter { $0.kind == "exam" || $0.kind == "off" }.prefix(3)
        if !events.isEmpty {
            SectionBox(header: L("接下來", "Coming Up"), verticalPadding: 6) {
                ForEach(Array(events.enumerated()), id: \.element.id) { index, event in
                    if index > 0 { RowDivider(inset: 38) }
                    Button { router.open(SchoolPage.calendar) } label: {
                        HStack(spacing: 14) {
                            Image(systemName: event.kind == "exam" ? "pencil.and.list.clipboard" : "sun.max")
                                .foregroundStyle(event.kind == "exam" ? Color.urgent : Color.brand).frame(width: 24).accessibilityHidden(true)
                            Text(event.title).foregroundStyle(Color.ink).lineLimit(1)
                            Spacer(minLength: 8)
                            Text(daysLeft(event.date)).foregroundStyle(Color.inkSecondary).monospacedDigit()
                        }
                        .font(.app(.body))
                        .sectionRow()
                        .contentShape(.rect)
                    }
                    .buttonStyle(.press)
                }
            }
        }
    }

    private func daysLeft(_ day: String) -> String {
        let n = HomeworkDay.offset(day)
        return n <= 0 ? L("今天", "Today") : n == 1 ? L("明天", "Tomorrow") : L("\(n) 天後", "In \(n) days")
    }
}
