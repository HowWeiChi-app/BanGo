// 第一次打開（或從舊版升上來）：開場動畫，再三頁設定（學校、年級、外觀）。
// 做法照捲字的 Welcome.swift 和 Onboarding.swift：「校板」兩個字翻上來，頁面標題靠左，選項是答案卡方格，
// 下面一排上一步／繼續，最底下是頁數條。按「完成並開始使用」才存學校和年級。
// 蓋在整個 App 上面，不是換掉它：底下的分頁一直在，換學校的通知（RootTabs 的 onChange）才收得到。

import SwiftUI
import UIKit

struct OnboardingView: View {
    @State private var introDone: Bool = {
        #if DEBUG
        // 測試用：`SIMCTL_CHILD_BANGO_ONBOARD=1` 跳過開場，直接停在那一頁（跟捲字的 JUANGO_ONBOARD 一樣）
        return ProcessInfo.processInfo.environment["BANGO_ONBOARD"] != nil
        #else
        return false
        #endif
    }()

    var body: some View {
        ZStack {
            if introDone {
                OnboardingPages().transition(.opacity)
            } else {
                IntroView { introDone = true }.transition(.opacity)
            }
        }
        .animation(.easeInOut(duration: 0.4), value: introDone)
        .background { PaperPage() }
    }
}

/// 「校板」兩個字一個一個翻上來，下面一條主色線和 BanGo。點一下跳過
private struct IntroView: View {
    var done: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var shown = false
    @State private var finished = false

    var body: some View {
        VStack(spacing: 14) {
            HStack(spacing: 4) {
                ForEach(Array("校板".enumerated()), id: \.offset) { index, character in
                    Text(String(character)).font(.app(size: 72, .bold)).foregroundStyle(Color.ink)
                        .rotation3DEffect(.degrees(shown || reduceMotion ? 0 : -90), axis: (1, 0, 0), anchor: .bottom)
                        .offset(y: shown || reduceMotion ? 0 : 36)
                        .opacity(shown ? 1 : 0)
                        .animation(.spring(duration: 0.7, bounce: 0.35).delay(Double(index) * 0.18), value: shown)
                }
            }
            Capsule().fill(Color.brand).frame(width: shown ? 120 : 0, height: 5)
                .animation(.easeOut(duration: 0.5).delay(0.55), value: shown)
            Text("BanGo").font(.app(.headline)).foregroundStyle(Color.inkSecondary)
                .opacity(shown ? 1 : 0)
                .animation(.easeOut(duration: 0.4).delay(0.8), value: shown)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .contentShape(.rect)
        .onTapGesture { finish() }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("校板")
        .task {
            shown = true
            // 每個字落下時輕震一下，線畫出來時再一下
            for (wait, weight) in [(0.3, 0.7), (0.18, 0.9), (0.4, 0.5)] {
                try? await Task.sleep(for: .seconds(wait))
                if Task.isCancelled || finished { return }
                Haptic.medium(weight)
            }
            try? await Task.sleep(for: .seconds(1.32))
            if !Task.isCancelled { finish() }
        }
    }

    private func finish() {
        if finished { return }
        finished = true
        done()
    }
}

private struct OnboardingPages: View {
    @Bindable private var settings = AppSettings.shared
    @State private var page = 0
    /// 學校、年級先記在這裡，最後一頁按完才存
    @State private var school: String?
    @State private var grade: Int?
    @State private var gradeChosen = false

    private static let pageCount = 3

    var body: some View {
        VStack(spacing: 0) {
            Group {
                switch page {
                case 0: schoolPage
                case 1: gradePage
                default: appearancePage
                }
            }
            .frame(maxHeight: .infinity)
            .transition(.asymmetric(insertion: .move(edge: .trailing).combined(with: .opacity),
                                    removal: .move(edge: .leading).combined(with: .opacity)))
            bottomBar.padding(.horizontal, 20)
            PageDots(count: Self.pageCount, index: page).padding(.horizontal, 20).padding(.vertical, 14)
        }
        .animation(.spring(duration: 0.45), value: page)
        #if DEBUG
        .task { if let p = Int(ProcessInfo.processInfo.environment["BANGO_ONBOARD"] ?? ""), (0..<Self.pageCount).contains(p) { page = p } }
        #endif
        .onAppear {
            // 舊版升上來：之前選過的學校、年級先勾好
            if school == nil, settings.schoolSaved { school = settings.schoolID }
            if let saved = GradeSetting.shared.grade { grade = saved; gradeChosen = true }
        }
    }

    // MARK: 頁面

    /// 頁面標題靠左，下面一行說這個選擇會怎樣（捲字的 header）
    private func header(_ title: String, _ note: String, symbol: String? = nil) -> some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 6) {
                Text(title).font(.app(size: 34, .bold)).foregroundStyle(Color.ink).accessibilityAddTraits(.isHeader)
                Text(note).font(.app(.subheadline)).foregroundStyle(Color.inkSecondary).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
            if let symbol { IllusStamp(symbol: symbol, size: 42) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 24).padding(.top, 36)
    }

    private var schoolPage: some View {
        let options: [(id: String, name: String, detail: String)] =
            School.all.map { ($0.id, $0.displayName, L($0.englishName, $0.name)) }
            + [(School.none.id, School.none.displayName, L("只用作業、課表、讀書計畫，考試自己填", "Homework, timetable and study plans only"))]
        return ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                header(L("學校", "School"), L("將顯示這間學校的公告和行事曆。之後可在設定更改。",
                                              "You’ll see this school’s notices and calendar. You can change it later in Settings."),
                       symbol: "building.columns.fill")
                MarkList(options.map { option in
                    MarkList.Row(title: option.name, detail: option.detail, on: school == option.id) { school = option.id }
                })
            }
            .padding(.bottom, 20)
        }
        .scrollBounceBehavior(.basedOnSize)
    }

    private var gradePage: some View {
        let options: [(Int?, String)] = [(1, GradeSetting.name(1)), (2, GradeSetting.name(2)), (3, GradeSetting.name(3)), (nil, L("先不選", "Not Now"))]
        return ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                header(L("年級", "Grade"), L("行事曆和學習歷程只顯示這個年級用得到的事，8 月會自己升一級。",
                                            "The calendar and portfolio show only your grade’s events. It moves up each August."))
                MarkList(options.map { value, name in
                    MarkList.Row(title: name, detail: nil, on: gradeChosen && grade == value) { grade = value; gradeChosen = true }
                })
            }
            .padding(.bottom, 20)
        }
        .scrollBounceBehavior(.basedOnSize)
    }

    private var appearancePage: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                header(L("外觀", "Appearance"), L("之後可在設定更改。", "You can change these later in Settings."))
                Text(L("深淺色", "Light or Dark")).font(.app(.headline)).foregroundStyle(Color.ink).padding(.horizontal, 24).padding(.top, 4)
                MarkList([(0, L("跟隨系統", "System")), (1, L("淺色", "Light")), (2, L("深色", "Dark"))].map { value, title in
                    MarkList.Row(title: title, detail: nil, on: settings.appearance == value, height: 52) { settings.appearance = value }
                })
                Text(L("字體", "Font")).font(.app(.headline)).foregroundStyle(Color.ink).padding(.horizontal, 24).padding(.top, 4)
                MarkList(AppFont.options.enumerated().map { index, font in
                    MarkList.Row(title: L(font.name, font.englishName), detail: nil, on: settings.fontStyle == index, height: 52) {
                        settings.fontStyle = index
                    }
                })
                Text(L("主題色", "Colour")).font(.app(.headline)).foregroundStyle(Color.ink).padding(.horizontal, 24).padding(.top, 4)
                ThemeGrid(selection: $settings.themeID).padding(.horizontal, 20).padding(.bottom, 24)
            }
        }
        .scrollIndicators(.hidden)
    }

    // MARK: 下面那排按鈕

    private var bottomBar: some View {
        HStack(spacing: 10) {
            if page > 0 {
                Button { page -= 1 } label: { Image(systemName: "chevron.left").font(.app(.headline)) }
                    .buttonStyle(PillButtonStyle()).frame(width: 64)
                    .accessibilityLabel(L("上一步", "Back"))
            }
            switch page {
            case 0:
                Button(L("繼續", "Continue")) { page = 1 }
                    .buttonStyle(PillButtonStyle(prominent: true)).disabled(school == nil)
            case 1:
                Button(L("繼續", "Continue")) { page = 2 }
                    .buttonStyle(PillButtonStyle(prominent: true)).disabled(!gradeChosen)
            default:
                Button(L("完成並開始使用", "Done")) { finish() }
                    .buttonStyle(PillButtonStyle(prominent: true))
            }
        }
    }

    private func finish() {
        guard let school else { return }
        withAnimation(.easeInOut(duration: 0.4)) {
            GradeSetting.shared.set(grade)
            settings.schoolID = school
            settings.onboarded = true
        }
    }
}

/// 一張卡片裡的選項，左邊是答案卡方格（捲字選解釋語言、字體的那種）
struct MarkList: View {
    struct Row {
        let title: String
        let detail: String?
        let on: Bool
        var height: CGFloat = 70
        let action: () -> Void
    }
    let rows: [Row]
    init(_ rows: [Row]) { self.rows = rows }

    var body: some View {
        VStack(spacing: 0) {
            ForEach(Array(rows.enumerated()), id: \.offset) { index, row in
                Button { Haptic.tick(); row.action() } label: {
                    HStack(spacing: 14) {
                        MarkBox(on: row.on)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(row.title).font(.app(.headline)).foregroundStyle(Color.ink)
                            if let detail = row.detail {
                                Text(detail).font(.app(.subheadline)).foregroundStyle(Color.inkSecondary).lineLimit(1)
                            }
                        }
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, 16).frame(minHeight: row.detail == nil ? min(row.height, 52) : row.height).contentShape(.rect)
                }
                .buttonStyle(.press)
                .accessibilityAddTraits(row.on ? .isSelected : [])
                if index < rows.count - 1 { Divider().padding(.leading, 54) }
            }
        }
        .outlinedHardShadow()
        .padding(.horizontal, 20)
    }
}

/// 答案卡的方格：沒選是空框，選了填滿打勾（捲字的 MarkBox）
struct MarkBox: View {
    let on: Bool
    var body: some View {
        RoundedRectangle(cornerRadius: 6)
            .fill(on ? Color.brand : .clear)
            .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(Color.secondary.opacity(on ? 0 : 0.6), lineWidth: 1.5))
            .overlay { if on { Image(systemName: "checkmark").font(.app(size: 13, .bold)).foregroundStyle(Color.onBrand) } }
            .frame(width: 24, height: 28)
            .animation(.snappy(duration: 0.2), value: on)
            .accessibilityHidden(true)
    }
}

/// 頁數條：走過的頁是主色（捲字的 PageDots）
struct PageDots: View {
    let count: Int
    let index: Int
    var body: some View {
        HStack(spacing: 6) {
            ForEach(0..<count, id: \.self) { i in
                RoundedRectangle(cornerRadius: 2).fill(i <= index ? Color.brand : Color.secondary.opacity(0.3))
                    .frame(maxWidth: .infinity).frame(height: 4)
            }
        }
        .animation(.snappy, value: index)
        .accessibilityHidden(true)
    }
}

/// 墨線框的徽記（捲字的 IllusStamp）。捲字用自己畫的插畫，校板沒有插畫，放 SF Symbol
struct IllusStamp: View {
    let symbol: String
    var size: CGFloat = 56

    var body: some View {
        let box = size + 18
        ZStack {
            RoundedRectangle(cornerRadius: box * 0.28, style: .continuous).fill(Color.inkShadow).offset(x: 1.5, y: 2)
            RoundedRectangle(cornerRadius: box * 0.28, style: .continuous).fill(Color.cardFill)
                .overlay { RoundedRectangle(cornerRadius: box * 0.28, style: .continuous).strokeBorder(Color.inkOutline, lineWidth: 2) }
            Image(systemName: symbol).font(.system(size: size * 0.6)).foregroundStyle(Color.brand)
        }
        .frame(width: box, height: box)
        .padding(.trailing, 1.5).padding(.bottom, 2)
        .accessibilityHidden(true)
    }
}

#Preview {
    OnboardingView()
}
