// 主畫面。最底層是五個分頁（RootTabs.swift），點進去的頁面從右邊疊上來：
//   分頁 ｜（分類時間軸）｜ 公告內頁 →（原文：App 裡的 Safari）
// 疊上來的頁面會蓋住分頁列。不用系統的導覽堆疊（NavigationStack 一層推一層），用自己的並排頁面（PageStack.swift）：
//   - 往右拉回上一層，頁面跟著手指走；在內頁往左拉，換到時間軸上面那則（比較新的）公告
//   - 每一頁有自己的工具列，換頁時工具列跟著頁面一起滑，不會在兩頁之間變形
//   - 移動中的頁面外圈有一圈亮邊和陰影

import SwiftUI

/// 記住目前在哪個分頁、第幾層、每一層放什麼；任何畫面都可以叫它換頁
@Observable
final class Router {
    /// 最底層選了哪個分頁
    var tab: RootTab = Demo.tab ?? .mine
    /// 目前看到的是第幾層：0 是分頁
    private(set) var depth = 0
    /// 從「分類」或內頁的標籤打開的那一類；沒有打開時是 nil
    private(set) var category: NoticeFilter?
    /// 從代理人頁「學校」卡片打開的子頁（行事曆、課表、學習歷程）
    private(set) var schoolPage: SchoolPage?
    /// 內頁顯示哪一則；沒有點進內頁時是 nil
    private(set) var article: Notice?

    /// 分類時間軸固定在第 1 層
    static let categoryDepth = 1
    /// 內頁疊在打開它的時間軸上面：從分頁點進來是第 1 層，從分類時間軸點進來是第 2 層
    var articleDepth: Int { category == nil ? 1 : 2 }

    var zoomed: ZoomedImage?          // 正在放大的圖片，任何頁面點圖片都設定這個
    var lastOpened: Notice.ID?        // 最後看的那則公告：時間軸上左邊用主色短條標出來
    var menu: PopMenu?                // 正在跳出來的選單
    var closeMorph: (() -> Void)?     // 右上角的膠囊展開著時，收起它
    var toast: String?                // 畫面下方短暫出現的提示，例如「已複製連結」
    var readingList: [Notice] = []    // 點進內頁時那個時間軸上的公告（由新到舊），內頁往左滑換到上面那則用

    /// 換頁動畫：不彈跳，乾脆
    static let animation = Animation.spring(duration: 0.35, bounce: 0)

    /// 目前露在最上面（或被內頁蓋住）的時間軸是不是這一種
    func isCurrent(_ filter: NoticeFilter, tab: RootTab?) -> Bool {
        if let category { return tab == nil && category == filter }
        return tab == self.tab
    }

    /// 從「分類」打開一種公告的時間軸
    func open(_ filter: NoticeFilter) {
        guard depth == 0 else { return }  // 連點兩下不會出事
        schoolPage = nil
        category = filter
        withAnimation(Self.animation) { depth = Self.categoryDepth }
    }

    /// 從「學校」卡片打開子頁
    func open(_ page: SchoolPage) {
        guard depth == 0 else { return }
        category = nil
        schoolPage = page
        withAnimation(Self.animation) { depth = Self.categoryDepth }
    }

    /// 從時間軸打開一則公告
    func open(_ notice: Notice, in list: [Notice]) {
        // 分類時間軸還在滑走的時候就點了分頁上的公告：先拿掉它，內頁才會疊在對的那一層
        if depth == 0 { category = nil; schoolPage = nil }
        guard depth == articleDepth - 1 else { return }
        readingList = list
        lastOpened = notice.id
        // 收鍵盤（從搜尋結果點進來時）：系統記得誰在打字，打開原文再關掉會把鍵盤叫回來
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
        article = notice
        withAnimation(Self.animation) { depth = articleDepth }
    }

    /// 從內頁點分類／主題：內頁滑走，底下就是那一類的時間軸
    func jump(to filter: NoticeFilter) {
        guard article != nil, depth == articleDepth else { return }
        withAnimation(Self.animation) {
            category = filter
            depth = Self.categoryDepth
        } completion: { [self] in cleanUp() }
    }

    /// 設定裡換了學校：舊學校的分類、內頁都不適用了
    func schoolChanged() {
        depth = 0
        category = nil
        schoolPage = nil
        article = nil
        readingList = []
        lastOpened = nil
    }

    /// 回到上一層
    func back() {
        guard depth > 0 else { return }
        withAnimation(Self.animation) { depth -= 1 } completion: { [self] in cleanUp() }
    }

    /// 拖曳放手後，直接設定停在哪一層（動畫由拖曳那邊負責）
    func settle(at newDepth: Int) {
        depth = newDepth
        cleanUp()
    }

    /// 已經滑走的頁面不用留著
    private func cleanUp() {
        if depth < articleDepth { article = nil }
        if depth < Self.categoryDepth { category = nil; schoolPage = nil }
    }

    /// 顯示一下提示，1.5 秒後自己消失
    func showToast(_ text: String) {
        toast = text
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(1.5))
            if self?.toast == text { self?.toast = nil }
        }
    }

    /// 時間軸上在目前這則上面的那則（比較新）；已經是最上面一則、或不在內頁時是 nil
    var newer: Notice? {
        guard let article, let index = readingList.firstIndex(where: { $0.id == article.id }), index > 0
        else { return nil }
        return readingList[index - 1]
    }

    /// 這一層往左拉，有沒有下一頁可以拉進來：只有內頁有，拉進上面那則（比較新的）公告
    var hasForward: Bool { depth == articleDepth && newer != nil }

    /// 往左拉到下一頁放手後，直接換過去（動畫由拖曳那邊負責）
    func settleForward() {
        guard let next = newer else { return }
        article = next          // 還是在內頁這一層，只是換成上面那則
        lastOpened = next.id    // 時間軸的標記跟著換到這則
    }
}

struct ContentView: View {
    @Environment(\.scenePhase) private var scenePhase
    @State private var store = NoticeStore()
    @State private var router = Router()
    @State private var agent = AgentStore()
    @State private var classroom = ClassroomStore()
    @State private var homework = HomeworkStore.shared
    @State private var calendar = SchoolCalendarStore()
    @State private var timetable = TimetableStore()
    @State private var portfolio = PortfolioStore()
    @State private var study = StudyPlanStore()
    @State private var closure = ClosureStore()

    private var needsPick: Bool { AppSettings.shared.needsOnboarding }

    var body: some View {
        ZStack {
            PageStack()
                .accessibilityHidden(needsPick)
            // 點圖片放大：直接蓋在 App 最上面，不是打開新畫面
            ZoomLayer()
            // 選單也蓋在最上面
            PopMenuLayer()
            ToastLayer()
            // 第一次打開的設定。蓋在上面而不是換掉底下：RootTabs 要一直在，才收得到換學校
            if needsPick {
                OnboardingView().transition(.opacity)
            }
        }
        .tint(Color.brand)
        .font(.app(.body))  // 設定裡選的字體
        .task {
            AppFont.shared.applyAppearance()  // 導覽列標題也用同一種字體
        }
        .environment(store)
        .environment(router)
        .environment(agent)
        .environment(classroom)
        .environment(homework)
        .environment(calendar)
        .environment(timetable)
        .environment(portfolio)
        .environment(study)
        .environment(closure)
        // 選完學校才下載（選之前 refresh 不做事）
        .task(id: needsPick) { await store.refreshIfStale() }
        // 桌面小工具：作業、課表、行事曆、年級有變就重寫給它的資料
        .task(id: "\(homework.open)|\(timetable.table.cells)|\(timetable.table.starts)|\(timetable.table.ends)|\(calendar.file?.updated ?? "")|\(calendar.schoolID)|\(GradeSetting.shared.grade ?? 0)|\(HomeworkDay.key(.now))") {
            WidgetBridge.update(homework: homework.open, timetable: timetable.table, calendar: calendar, grade: GradeSetting.shared.grade)
        }
        // 學習歷程提醒：年級、學校、行事曆、自己加的、開關有變就重排
        .task(id: "\(GradeSetting.shared.grade ?? 0)|\(calendar.schoolID)|\(calendar.file?.updated ?? "")|\(portfolio.remind)|\(portfolio.own)") {
            await portfolio.schedule(portfolio.deadlines(calendar: calendar.portfolioEvents(for: GradeSetting.shared.grade)))
        }
        // 行事曆跟著學校換；停課消息看學校所在的縣市
        .task(id: "\(AppSettings.shared.schoolID)|\(needsPick)") {
            guard !needsPick else { return }
            await calendar.refreshIfStale(AppSettings.shared.school)
            await closure.refresh(county: AppSettings.shared.school.county, force: true)
        }
        .preferredColorScheme(Demo.isOn ? (Demo.isDark ? .dark : .light) : nil)
        .onAppear { AppSettings.shared.applyAppearance() }
        .task {
            guard let title = Demo.openTitle,
                  let notice = store.semesterNotices.first(where: { $0.title.hasPrefix(title) }) else { return }
            router.open(notice, in: store.myNotices)
        }
        // 從背景回到 App 也更新；10 分鐘內更新過就不重複下載
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                Task { await store.refreshIfStale() }
                Task { await classroom.refreshIfStale() }
                homework.load()  // 捷徑在背景記的作業
                if !needsPick {
                    Task { await calendar.refreshIfStale(AppSettings.shared.school) }
                    Task { await closure.refresh(county: AppSettings.shared.school.county) }
                }
            }
        }
    }
}

#Preview {
    ContentView()
}
