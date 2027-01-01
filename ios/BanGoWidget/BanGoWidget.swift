// 桌面和鎖定畫面的小工具：現在／下一節課、還沒交的作業、行事曆下一件事。
// 資料是 App 寫的 widget.json（WidgetData.swift），App 沒打開過就提示先打開。

import SwiftUI
import WidgetKit

struct Entry: TimelineEntry {
    let date: Date
    let day: WidgetDay?
}

struct Provider: TimelineProvider {
    func placeholder(in context: Context) -> Entry { Entry(date: .now, day: sample) }
    func getSnapshot(in context: Context, completion: @escaping (Entry) -> Void) {
        completion(Entry(date: .now, day: WidgetSnapshot.load().map { WidgetDay($0, at: .now) } ?? sample))
    }

    /// 每一節上下課、下午 4 點、半夜各換一次
    func getTimeline(in context: Context, completion: @escaping (Timeline<Entry>) -> Void) {
        let now = Date.now
        guard let snap = WidgetSnapshot.load() else {
            completion(Timeline(entries: [Entry(date: now, day: nil)], policy: .after(now.addingTimeInterval(3600))))
            return
        }
        let cal = Taipei.calendar
        let midnight = cal.startOfDay(for: cal.date(byAdding: .day, value: 1, to: now)!)
        var times: Set<Date> = [now, midnight]
        for text in snap.starts + snap.ends + ["16:00"] {
            if let m = Taipei.minutes(text), let t = cal.date(bySettingHour: m / 60, minute: m % 60, second: 0, of: now), t > now { times.insert(t) }
        }
        let entries = times.sorted().map { Entry(date: $0, day: WidgetDay(snap, at: $0)) }
        completion(Timeline(entries: entries, policy: .after(midnight)))
    }

    private var sample: WidgetDay {
        var d = WidgetDay()
        d.label = "下一節 10:10"
        d.highlight = "數學"
        d.classes = ["英文", "物理", "國文"]
        d.homework = [("數學 習作 2-1", "明天交", true), ("英文 L5 單字", "1/4 交", false)]
        d.event = "1/18 期末考（22 天後）"
        return d
    }
}

private extension Color {
    /// App 預設的主色（鳳凰紅，跟捲字一樣）；深色模式往白色提亮 46%，深底上才看得清楚
    static let widgetBrand = Color(light: Color(red: 0xA3 / 255, green: 0x16 / 255, blue: 0x2E / 255), dark: Color(red: 205 / 255, green: 129 / 255, blue: 142 / 255))
    /// 頁底：鳳凰紅色相的淡淡一層（跟 App 的算法一樣）
    static let paper = Color(light: Color(red: 249 / 255, green: 231 / 255, blue: 234 / 255), dark: Color(red: 51 / 255, green: 36 / 255, blue: 38 / 255))
    static let urgentRed = Color(light: Color(red: 0.72, green: 0.16, blue: 0.16), dark: Color(red: 1, green: 0.45, blue: 0.42))

    init(light: Color, dark: Color) {
        self = Color(UIColor { $0.userInterfaceStyle == .dark ? UIColor(dark) : UIColor(light) })
    }
}

struct BanGoWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: Entry

    var body: some View {
        Group {
            if let day = entry.day {
                switch family {
                case .accessoryRectangular: lockScreen(day)
                case .systemMedium: medium(day)
                default: small(day)
                }
            } else {
                Text("打開校板一次，這裡就會出現課表和作業").font(.footnote).foregroundStyle(.secondary)
            }
        }
        .containerBackground(for: .widget) { Color.paper }
    }

    private func classBlock(_ day: WidgetDay, limit: Int) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(day.label).font(.caption.weight(.semibold)).foregroundStyle(Color.widgetBrand)
            if let now = day.highlight {
                Text(now).font(.title2.weight(.bold)).lineLimit(1).minimumScaleFactor(0.7)
            }
            let rest = day.classes.prefix(limit)
            if !rest.isEmpty {
                Text(rest.joined(separator: "、")).font(.caption).foregroundStyle(.secondary).lineLimit(2)
            } else if day.highlight == nil {
                Text("還沒填課表").font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    private func homeworkBlock(_ day: WidgetDay, limit: Int) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            if day.homework.isEmpty {
                Text("沒有要交的作業").font(.caption).foregroundStyle(.secondary)
            }
            ForEach(Array(day.homework.prefix(limit).enumerated()), id: \.offset) { _, work in
                HStack(spacing: 4) {
                    Text(work.title).font(.caption.weight(.medium)).lineLimit(1)
                    Spacer(minLength: 2)
                    Text(work.when).font(.caption2.weight(.semibold)).foregroundStyle(work.urgent ? Color.urgentRed : Color.widgetBrand)
                }
            }
        }
    }

    private func small(_ day: WidgetDay) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            classBlock(day, limit: 3)
            Spacer(minLength: 0)
            homeworkBlock(day, limit: 2)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func medium(_ day: WidgetDay) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .top, spacing: 14) {
                classBlock(day, limit: 6).frame(maxWidth: .infinity, alignment: .leading)
                VStack(alignment: .leading, spacing: 4) {
                    Text("作業").font(.caption.weight(.semibold)).foregroundStyle(Color.widgetBrand)
                    homeworkBlock(day, limit: 3)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            Spacer(minLength: 0)
            if let event = day.event {
                Label(event, systemImage: "calendar").font(.caption2).foregroundStyle(.secondary).lineLimit(1)
            }
        }
    }

    private func lockScreen(_ day: WidgetDay) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(day.highlight.map { "\(day.label) \($0)" } ?? "\(day.label) \(day.classes.prefix(3).joined(separator: "、"))")
                .font(.headline).lineLimit(1)
            if let work = day.homework.first {
                Text("\(work.title) · \(work.when)").font(.caption).lineLimit(1)
            } else if let event = day.event {
                Text(event).font(.caption).lineLimit(1)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

@main
struct BanGoWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "BanGoToday", provider: Provider()) { BanGoWidgetView(entry: $0) }
            .configurationDisplayName("校板今天")
            .description("現在或下一節課、還沒交的作業、行事曆下一件事。")
            .supportedFamilies([.systemSmall, .systemMedium, .accessoryRectangular])
    }
}
