// 設定頁：從「我的」右上角打開的 sheet（跟捲字一樣），版面照捲字的設定：
//   - 會打開子頁的列：主色方塊圖示、名稱、第二行寫目前的設定（訂閱的類別、主題、顯示內容）
//   - 選一個值的列：右邊寫目前的值，點了跳出選單（學校、語言、字體）
//   - 顏色是一格一格的色票
// 子頁在這張 sheet 裡從右邊推進來。sheet 有自己的 Router 和選單層：App 的選單層在 sheet 後面，開了會看不到。

import SwiftUI
import UIKit

/// 設定的子頁
enum SettingsPage: String {
    case categories, topics, display, about

    @MainActor var title: String {
        switch self {
        case .categories: L("訂閱的類別", "Subscribed Categories")
        case .topics: L("訂閱的主題", "Subscribed Topics")
        case .display: L("顯示內容", "Display")
        case .about: L("關於與授權", "About & License")
        }
    }

    var symbol: String {
        switch self {
        case .categories: "square.grid.2x2.fill"
        case .topics: "number"
        case .display: "eye.fill"
        case .about: "info.circle.fill"
        }
    }
}

struct SettingsSheet: View {
    @Environment(NoticeStore.self) private var store
    @Environment(ClassroomStore.self) private var classroom
    @Environment(HomeworkStore.self) private var homework
    @Environment(TimetableStore.self) private var timetable
    @Environment(StudyPlanStore.self) private var study
    @Environment(PortfolioStore.self) private var portfolio
    @Environment(\.webAuthenticationSession) private var webAuthenticationSession
    @Environment(\.dismiss) private var dismiss
    @Bindable private var settings = AppSettings.shared
    @State private var scroller = ListScroller()
    /// 這張 sheet 自己的選單層用的（App 的在 sheet 後面）
    @State private var router = Router()
    /// 推進來的子頁
    @State private var page: SettingsPage?
    @State private var confirmReplay = false
    @State private var confirmRecords = false
    @State private var confirmWipe = false
    /// 重做初始設定：等設定頁關完才打開，不然會被這張 sheet 蓋住
    var onReplay: () -> Void = {}
    #if !CONTEST
    private let repoURL = URL(string: "https://github.com/HowWeiChi-app/BanGo")!
    #endif

    var body: some View {
        ZStack {
            NavigationStack {
                ScrollView {
                    VStack(alignment: .leading, spacing: Ink.gap) {
                        SectionBox(header: L("學校", "School")) {
                            MenuPickerRow(title: L("看哪一間的公告", "Show Notices From"), selection: Binding(get: { settings.school.id }, set: { settings.schoolID = $0 }),
                                          options: School.choices.map { ($0.id, $0.displayName) })
                        }
                        SectionBox(header: L("公告", "Notices"), verticalPadding: 6) {
                            link(.categories, subscribed(store.categories))
                            RowDivider(inset: 42)
                            link(.topics, subscribed(store.topics))
                            RowDivider(inset: 42)
                            link(.display, store.showUnrelated ? L("顯示所有公告", "Every notice") : L("只顯示跟學生有關的", "Only notices for students"))
                        }
                        if Classroom.isEnabled { classroomSection }
                        appearance
                        help
                        reset
                    }
                    .pageContent()
                    .background(ScrollViewFinder(scroller: scroller))
                }
                .inkPage(scroller, tab: nil)
                .navigationTitle(L("設定", "Settings"))
                // 子頁照捲字用系統的推入：舊頁往左讓、可以拉著邊緣返回
                .navigationDestination(item: $page) { SettingsSubpage(page: $0) }
            }
            .inkBar {
                if page != nil {
                    CircleButton(icon: "chevron.left", label: L("返回", "Back")) { page = nil }
                        .transition(.opacity)
                }
            } trailing: {
                if page == nil {
                    CircleButton(icon: "checkmark", label: L("完成", "Done")) { dismiss() }
                        .transition(.opacity)
                }
            }
            .animation(.snappy(duration: 0.25), value: page)
            PopMenuLayer().zIndex(2)
        }
        .environment(router)
        .appAlert(L("重做初始設定？", "Redo the first-launch setup?"), message: L("會回到選學校、年級和外觀那幾頁，作業和紀錄都不會動。", "You’ll pick your school, grade and look again. Nothing is deleted."),
                  isPresented: $confirmReplay) {
            Button(L("重做", "Redo")) { onReplay(); dismiss() }
            Button(L("取消", "Cancel"), role: .cancel) {}
        }
        .appAlert(L("清除完成紀錄？", "Clear your records?"), message: L("「我的」的連續天數和日曆會歸零。作業、課表和讀書計畫不會動。", "Your streak and calendar in Me go back to zero. Homework, timetable and plans stay."),
                  isPresented: $confirmRecords) {
            Button(L("清除紀錄", "Clear Records"), role: .destructive) { ActivityLog.shared.clear() }
            Button(L("取消", "Cancel"), role: .cancel) {}
        }
        .appAlert(L("清除作業、課表和讀書計畫？", "Clear homework, timetable and study plan?"),
                  message: L("所有作業（含已完成的）、課表和上下課時間、讀書計畫、自己加的截止日都會刪掉，「我的」的紀錄也會歸零。學校、訂閱和外觀不會動。",
                             "All homework, your timetable and bell times, the study plan, your own deadlines and your records are deleted. School, subscriptions and appearance stay."),
                  isPresented: $confirmWipe) {
            Button(L("全部清除", "Clear All"), role: .destructive) {
                homework.deleteAll()
                timetable.update { $0 = Timetable() }
                study.clear()
                portfolio.deleteAll()
                ActivityLog.shared.clear()
            }
            Button(L("取消", "Cancel"), role: .cancel) {}
        }
    }

    // MARK: 說明、重設

    private var help: some View {
        SectionBox(header: L("說明", "Help"), footer: aboutNote) {
            #if !CONTEST
            button(L("重做初始設定", "Redo First-Launch Setup")) { confirmReplay = true }
            Divider()
            #endif
            #if CONTEST
            value(L("展示版本", "Showcase"), L("學校和公告都是虛構的", "Fictional school and notices"))
            Divider()
            #else
            if let lastChecked = store.lastChecked {
                // App 最後一次成功向伺服器確認的時間，公告沒變動也會更新
                value(L("最後一次檢查更新", "Last Update Check"), lastChecked)
                Divider()
            }
            #endif
            value(L("版本", "Version"), Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "")
            Divider()
            Button { page = .about } label: {
                HStack {
                    Text(SettingsPage.about.title).font(.app(.body)).foregroundStyle(Color.ink)
                    Spacer()
                    Chevron()
                }
                .sectionRow()
                .contentShape(.rect)
            }
            .buttonStyle(.press)
        }
    }

    private var reset: some View {
        SectionBox(header: L("重設與清除", "Reset")) {
            button(L("清除完成紀錄", "Clear Records"), destructive: true) { confirmRecords = true }
            Divider()
            button(L("清除作業、課表和讀書計畫", "Clear Homework, Timetable & Plan"), destructive: true) { confirmWipe = true }
        }
    }

    private func button(_ title: String, destructive: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title).font(.app(.body)).foregroundStyle(destructive ? Color.red : Color.brand)
                .frame(maxWidth: .infinity, alignment: .leading)
                .sectionRow()
                .contentShape(.rect)
        }
        .buttonStyle(.press)
    }

    /// 第二行的摘要，例如「教務、學務、輔導」
    private func subscribed(_ names: [String]) -> String {
        let on = names.filter(store.isSubscribed)
        return on.isEmpty ? L("沒有訂閱", "None") : on.map { TagName.display($0) }.joined(separator: L("、", ", "))
    }

    private func link(_ page: SettingsPage, _ detail: String) -> some View {
        Button { self.page = page } label: {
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
                Chevron()
            }
            .padding(.vertical, 10)
            .contentShape(.rect)
        }
        .buttonStyle(.press)
        .accessibilityElement(children: .combine)
    }

    // MARK: Google Classroom（Classroom.clientID 填了才出現）

    private var classroomSection: some View {
        SectionBox(header: "Google Classroom", footer: classroomNote, verticalPadding: 6) {
            if classroom.isSignedIn {
                PopMenuButton(items: {
                    [PopMenu.Item(title: L("重新整理", "Refresh"), icon: "arrow.clockwise") { Task { await classroom.refresh() } },
                     PopMenu.Item(title: L("中斷連結", "Disconnect"), icon: "xmark.circle") { Task { await classroom.signOut() } }]
                }) {
                    classroomRow(L("已連結", "Connected"))
                }
                .buttonStyle(.press)
            } else {
                Button { Task { await classroom.signIn(with: webAuthenticationSession) } } label: {
                    classroomRow(L("用學校帳號登入，作業截止日會出現在待辦", "Sign in with your school account to see due dates in To-Dos"))
                }
                .buttonStyle(.press)
            }
        }
    }

    private func classroomRow(_ detail: String) -> some View {
        HStack(spacing: 12) {
            Image(systemName: "graduationcap.fill")
                .font(.app(.subheadline, .semibold))
                .foregroundStyle(Color.onBrand)
                .frame(width: 30, height: 30)
                .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.brand))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(classroom.isSignedIn ? "Google Classroom" : L("連結 Google Classroom", "Connect Google Classroom"))
                    .font(.app(.headline)).foregroundStyle(Color.ink)
                Text(detail).font(.app(.footnote, .semibold)).foregroundStyle(Color.inkSecondary).lineLimit(1)
            }
            Spacer(minLength: 0)
            if classroom.isLoading { ProgressView() } else { Chevron() }
        }
        .padding(.vertical, 10)
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
    }

    private var classroomNote: String {
        switch classroom.failure {
        case .cancelled: L("沒有連上。如果登入時看到「已封鎖存取權」，是學校不允許學生帳號連結外部 App，要請學校資訊組開放。",
                           "Not connected. If Google said access is blocked, your school doesn’t allow outside apps. Ask your school’s IT staff.")
        case .missingScopes: L("要勾選「看課程」和「看作業」兩個權限才抓得到作業，請再連結一次。",
                               "Both permissions (courses and coursework) are needed. Please connect again.")
        case .signedOut: L("連結已失效，請再連結一次。", "The connection expired. Please connect again.")
        case .denied: L("Google 不讓這個帳號讀取 Classroom，可能是學校沒有開放，要請學校資訊組確認。",
                        "Google didn’t allow this account to read Classroom. Your school may need to allow it.")
        case .network: L("沒有更新到作業，連上網路後再試一次。", "Couldn’t update. Check your connection and try again.")
        case nil: L("只讀取你的課程和還沒交的作業，不會改任何東西。作業存在這支 iPhone 上，不會上傳。",
                    "Only reads your courses and unfinished work, and never changes anything. Stored on this iPhone, never uploaded.")
        }
    }

    private var appearance: some View {
        SectionBox(header: L("外觀", "Appearance"), footer: fontNote, verticalPadding: 6) {
            MenuPickerRow(title: L("外觀", "Appearance"), selection: $settings.appearance,
                          options: [(0, L("跟隨系統", "System")), (1, L("淺色", "Light")), (2, L("深色", "Dark"))])
            Divider()
            Toggle(L("震動回饋", "Haptics"), isOn: $settings.haptics).font(.app(.body)).tint(Color.brand).sectionRow()
            Divider()
            MenuPickerRow(title: L("語言", "Language"), selection: $settings.language, options: [("zh", "中文"), ("en", "English")])
            Divider()
            MenuPickerRow(title: L("字體", "Font"), selection: $settings.fontStyle, options: AppFont.options.enumerated().map { index, font in
                (index, settings.isEnglish ? font.englishName : font.name)
            })
            Divider()
            ThemeGrid(selection: $settings.themeID).padding(.vertical, 10)
        }
    }

    private var fontNote: String {
        if let name = AppFont.shared.downloading {
            L("正在下載\(name)…", "Downloading \(name)…")
        } else if let name = AppFont.shared.failed {
            L("\(name)下載失敗，連上網路後再選一次。", "\(name) failed to download. Connect to the internet and choose it again.")
        } else {
            L("公告內容是校網的原文，不會翻譯。", "Notices are shown as posted on the school site and aren’t translated.")
        }
    }

    /// 打開 Classroom 之後就不能說「不需要登入」了
    private var aboutNote: String {
        Classroom.isEnabled
            ? L("只讀取各校校網的公開公告，看公告不需要登入；只有連結 Classroom 才要登入學校帳號。代理人在手機上讀公告和作業，不會上傳。大約每 10 分鐘檢查一次校網。還沒有推播通知，請打開 App 下拉更新，或加入 Discord 公告頻道。",
                "Only reads public notices from school websites. Reading notices needs no sign-in; only connecting Classroom asks for your school account. The agent works on this iPhone and uploads nothing. Sites are checked about every 10 minutes. There are no push notifications yet, so pull to refresh or join the Discord channel.")
            : L("只讀取各校校網的公開公告，不需要登入，代理人在手機上讀公告，不會收集任何個人資料。大約每 10 分鐘檢查一次校網。還沒有推播通知，請打開 App 下拉更新，或加入 Discord 公告頻道。",
                "Only reads public notices from school websites. No sign-in needed. The agent reads notices on this iPhone, and no personal data is collected. Sites are checked about every 10 minutes. There are no push notifications yet, so pull to refresh or join the Discord channel.")
    }

    private func value(_ title: String, _ value: String) -> some View {
        HStack {
            Text(title).foregroundStyle(Color.ink)
            Spacer()
            Text(value).foregroundStyle(Color.inkSecondary)
        }
        .font(.app(.body))
        .sectionRow()
        .accessibilityElement(children: .combine)
    }
}

/// 列最右邊的箭頭
private struct Chevron: View {
    var body: some View {
        Image(systemName: "chevron.right").font(.app(.footnote, .semibold)).foregroundStyle(Color.inkTertiary).accessibilityHidden(true)
    }
}

/// 設定的子頁：大標題，下面一張卡片放開關
struct SettingsSubpage: View {
    @Environment(NoticeStore.self) private var store
    let page: SettingsPage
    @State private var scroller = ListScroller()

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Ink.gap) {
                switch page {
                case .categories:
                    SectionBox(footer: L("訂閱的會出現在「我的公告」。依公告是哪個處室、哪種事情分類。",
                                         "Subscriptions appear in My Notices. Grouped by office and type of notice.")) {
                        toggles(store.categories) { TagName.display($0) }
                    }
                case .topics:
                    SectionBox(footer: L("比類別更細，把同一件事的公告收在一起。#停課 是緊急公告，建議保持開啟。",
                                         "Narrower than categories: notices about the same thing, together. #停課 is for emergencies, so keep it on.")) {
                        toggles(store.topics) { "#\(TagName.display($0))" }
                    }
                case .display:
                    SectionBox(footer: L("例如教師研習、標案。打開後會出現在「全部公告」，顏色比較淡。",
                                         "Like teacher training and tenders. They appear faded in All Notices.")) {
                        toggle(L("顯示跟學生無關的公告", "Show notices not for students"),
                               Binding(get: { store.showUnrelated }, set: { store.showUnrelated = $0 }))
                    }
                case .about:
                    SectionBox(header: L("授權", "License"),
                               footer: L("可以自由使用、修改和分享，但不能拿來賺錢。公告的內容屬於各校。",
                                         "Free to use, change and share, but not for commercial use. Notice content belongs to each school.")) {
                        row(L("授權條款", "License"), "PolyForm Noncommercial 1.0.0")
                        Divider()
                        row(L("著作權", "Copyright"), "© 2026–2027 HowWeiChi")
                    }
                    #if !CONTEST
                    SectionBox {
                        Link(destination: URL(string: "https://github.com/HowWeiChi-app/BanGo")!) {
                            HStack {
                                Text(L("原始碼", "Source Code")).font(.app(.body)).foregroundStyle(Color.ink)
                                Spacer()
                                Image(systemName: "arrow.up.right").font(.app(.footnote, .semibold)).foregroundStyle(Color.inkTertiary)
                            }
                            .sectionRow()
                            .contentShape(.rect)
                        }
                        .buttonStyle(.press)
                    }
                    #endif
                }
            }
            .pageContent()
        }
        .inkPage(scroller, tab: nil)
        .navigationTitle(page.title)
        // 返回鈕畫在外面（InkBar），系統的藏起來；藏了以後右滑返回要自己接回去
        .navigationBarBackButtonHidden()
        .background(SwipeBack())
    }

    private func row(_ title: String, _ value: String) -> some View {
        HStack {
            Text(title).foregroundStyle(Color.ink)
            Spacer()
            Text(value).foregroundStyle(Color.inkSecondary)
        }
        .font(.app(.body))
        .sectionRow()
        .accessibilityElement(children: .combine)
    }

    private func toggles(_ names: [String], title: @escaping (String) -> String) -> some View {
        ForEach(Array(names.enumerated()), id: \.element) { index, name in
            if index > 0 { Divider() }
            toggle(title(name), Binding(get: { store.isSubscribed(name) }, set: { store.setSubscribed(name, $0) }))
        }
    }

    private func toggle(_ title: String, _ on: Binding<Bool>) -> some View {
        Toggle(title, isOn: on).font(.app(.body)).tint(Color.brand).sectionRow().tickFeedback(on.wrappedValue)
    }
}

/// 系統返回鈕藏起來的頁面，保留從左邊緣拉回去的手勢（捲字的 NavPopObserver）
private struct SwipeBack: UIViewControllerRepresentable {
    func makeUIViewController(context: Context) -> Controller { Controller() }
    func updateUIViewController(_ vc: Controller, context: Context) {}

    final class Controller: UIViewController {
        /// 系統原本的 delegate：離開這頁要還回去，停在第一頁時手勢才不會亂啟動
        private weak var original: (any UIGestureRecognizerDelegate)?
        private weak var gesture: UIGestureRecognizer?

        override func viewDidDisappear(_ animated: Bool) {
            super.viewDidDisappear(animated)
            if let original { gesture?.delegate = original }
        }
        override func didMove(toParent parent: UIViewController?) {
            super.didMove(toParent: parent)
            enable()
        }
        override func viewDidAppear(_ animated: Bool) {
            super.viewDidAppear(animated)
            enable()
        }
        private func enable() {
            guard let nav = navigationController, nav.viewControllers.count > 1 else { return }
            nav.interactivePopGestureRecognizer?.isEnabled = true
            gesture = nav.interactivePopGestureRecognizer
            if let current = gesture?.delegate { original = current }
            gesture?.delegate = nil
        }
    }
}

/// 選顏色：每一格是頁底顏色的小方塊，下面一條主色寫著名字，名字用頁底的顏色（JuanGo 的 ThemeGrid）。
/// 每格同一圈墨線，選中的外面再加一圈主色。色票的紙色固定是淺色的（捲字也是）
struct ThemeGrid: View {
    @Binding var selection: String

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 18, style: .continuous)
        let themes = AppTheme.all
        VStack(spacing: 10) {
            ForEach(Array(stride(from: 0, to: themes.count, by: 3)), id: \.self) { start in
                HStack(spacing: 10) {
                    ForEach(start..<(start + 3), id: \.self) { index in
                        if index < themes.count {
                            swatch(themes[index], shape).frame(maxWidth: .infinity)
                        } else {
                            Color.clear.frame(maxWidth: .infinity, maxHeight: 1)
                        }
                    }
                }
            }
        }
    }

    private func swatch(_ theme: AppTheme, _ shape: RoundedRectangle) -> some View {
        let on = selection == theme.id
        return Button { Haptic.tick(); selection = theme.id } label: {
            VStack(alignment: .leading, spacing: 0) {
                Text("Aa").font(.app(.title3, .bold)).foregroundStyle(theme.accent)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(10)
                Spacer(minLength: 0)
                HStack {
                    Text(theme.displayName).lineLimit(1).minimumScaleFactor(0.8)
                    Spacer(minLength: 0)
                    if on { Image(systemName: "checkmark") }
                }
                .font(.app(.caption, .bold))
                .foregroundStyle(theme.swatch)
                .padding(.horizontal, 10)
                .frame(height: 28)
            }
            .frame(height: 76)
            // 紙色和色帶畫在同一層：色帶另外當背景的話，外框裁切會把它的上緣兩角也切圓
            .background(LinearGradient(stops: [.init(color: theme.swatch, location: 48.0 / 76), .init(color: theme.accent, location: 48.0 / 76)],
                                       startPoint: .top, endPoint: .bottom))
            .clipShape(shape)
            .overlay(shape.strokeBorder(Color.inkOutline, lineWidth: Ink.line))
            .background {
                // 選中的外圈：沿著色票同一條路徑往外描，1pt 的縫加 2pt 的圈
                if on {
                    ZStack {
                        shape.stroke(theme.accent, lineWidth: 6)
                        shape.stroke(.black, lineWidth: 2).blendMode(.destinationOut)
                    }
                    .compositingGroup()
                }
            }
            .padding(3)
        }
        .buttonStyle(.press)
        .accessibilityLabel(theme.displayName)
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}
