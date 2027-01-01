// 最底層的五個分頁：公告、探索、代理人、待辦、我的。安排跟 JuanGo、WenGo 一樣：中間放主要動作，最後一個是「我的」。
// 分頁列是系統的，做法跟 JuanGo 一樣（TabBar.swift）：只換圖示（bango.* symbol set，和 juango.*、wengo.* 同一套線條），
// 再用 UIKit 在玻璃底座的圖層上加一圈墨線。再點一次目前的分頁，那一頁捲回最上面。

import SwiftUI
import UIKit

enum RootTab: String, Hashable, CaseIterable {
    case mine, browse, agent, todo, settings

    /// Assets 裡的 symbol set
    var symbol: String {
        switch self {
        case .mine: "bango.notice"
        case .browse: "bango.explore"
        case .agent: "bango.agent"
        case .todo: "bango.todo"
        case .settings: "bango.person"
        }
    }

    @MainActor var label: String {
        switch self {
        case .mine: L("公告", "Notices")
        case .browse: L("探索", "Explore")
        case .agent: L("代理人", "Agent")
        case .todo: L("待辦", "To-Dos")
        case .settings: L("我的", "Me")
        }
    }

    /// 先畫成固定大小的圖：直接給 symbol 的話，系統分頁列會把它縮得很小
    @MainActor var icon: Image {
        if let cached = Self.icons[self] { return Image(uiImage: cached) }
        let config = UIImage.SymbolConfiguration(pointSize: 24, weight: .regular)
        let base = UIImage(named: symbol, in: nil, with: config) ?? UIImage()
        let drawn = UIGraphicsImageRenderer(size: base.size).image { _ in base.draw(at: .zero) }
            .withRenderingMode(.alwaysTemplate)
        Self.icons[self] = drawn
        return Image(uiImage: drawn)
    }
    @MainActor private static var icons: [RootTab: UIImage] = [:]
}

struct RootTabs: View {
    @Environment(Router.self) private var router
    @Environment(NoticeStore.self) private var store
    @Environment(AgentStore.self) private var agent
    /// 打開過代理人或待辦才開始整理公告。只在這裡啟動：兩頁各自啟動會互相取消，正在讀的那則會被跳過
    @State private var needsAgent = false

    var body: some View {
        @Bindable var router = router
        TabView(selection: $router.tab) {
            Tab(value: RootTab.mine) { NoticeTimeline(filter: .mine, tab: .mine) } label: { label(.mine) }
            Tab(value: RootTab.browse) { BrowseView() } label: { label(.browse) }
            Tab(value: RootTab.agent) { AgentView() } label: { label(.agent) }
            Tab(value: RootTab.todo) { TodoView() } label: { label(.todo) }
            Tab(value: RootTab.settings) { ProfileView() } label: { label(.settings) }
        }
        .background(TabBarStyler())
        .tint(Color.brand)
        .onChange(of: router.tab, initial: true) { _, tab in
            if tab == .agent || tab == .todo { needsAgent = true }
        }
        // 第一次打開、公告更新、改了訂閱：把還沒整理的補完
        .task(id: needsAgent ? store.myNotices.map(\.id) : nil) {
            if needsAgent { agent.sync(store.myNotices) }
        }
        // 換學校（在「探索」或設定）：舊學校的分類、讀到哪裡都不適用了，載入那間學校的公告
        .onChange(of: AppSettings.shared.schoolID) {
            router.schoolChanged()
            agent.schoolChanged()
            store.schoolChanged()
        }
    }

    private func label(_ tab: RootTab) -> some View {
        tab.icon.accessibilityLabel(tab.label)
    }
}

extension Notification.Name {
    /// 再點一次已選取的分頁（object 是 RootTab）
    static let tabReselected = Notification.Name("bango.tabReselected")
}

/// 系統分頁列的墨線外框，和「再點一次」的偵測
private struct TabBarStyler: UIViewControllerRepresentable {
    func makeUIViewController(context: Context) -> StylerController { StylerController() }
    func updateUIViewController(_ controller: StylerController, context: Context) { controller.apply() }

    final class StylerController: UIViewController {
        private var timer: Timer?
        private weak var platter: UIView?
        private var sizeWatch: NSKeyValueObservation?
        private var applied: (CGSize, Bool)?
        private weak var reselectBar: UITabBar?

        override func viewDidAppear(_ animated: Bool) {
            super.viewDidAppear(animated)
            // 系統的浮動列比 SwiftUI 晚排好：找到之前每 0.25 秒找一次，之後每秒只做便宜的檢查
            timer?.invalidate()
            var tries = 0
            timer = Timer.scheduledTimer(withTimeInterval: 0.25, repeats: true) { [weak self] timer in
                MainActor.assumeIsolated {
                    guard let self else { timer.invalidate(); return }
                    tries += 1
                    self.apply()
                    guard self.platter != nil || tries >= 40 else { return }
                    timer.invalidate()
                    self.timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
                        MainActor.assumeIsolated { self?.apply() }
                    }
                }
            }
        }

        override func viewDidDisappear(_ animated: Bool) {
            super.viewDidDisappear(animated)
            timer?.invalidate()
        }

        func apply() {
            installReselect()
            guard let window = view.window else { return }
            if platter?.window == nil {
                applied = nil
                platter = Self.findPlatter(in: window).map { Self.glass(in: $0) }
                // 按住時系統把玻璃放大：圓角跟著新尺寸改
                sizeWatch = platter?.layer.observe(\.bounds) { [weak self] _, _ in
                    MainActor.assumeIsolated { self?.apply() }
                }
            }
            guard let platter else { return }
            let dark = platter.traitCollection.userInterfaceStyle == .dark
            if let applied, applied.0 == platter.bounds.size, applied.1 == dark { return }
            applied = (platter.bounds.size, dark)
            let layer = platter.layer
            layer.cornerRadius = min(platter.bounds.width, platter.bounds.height) / 2
            layer.cornerCurve = .continuous
            layer.borderWidth = Ink.line
            layer.borderColor = UIColor(Color.inkOutline).resolvedColor(with: platter.traitCollection).cgColor
        }

        // MARK: 再點一次

        /// 記住手指按下去時選的是哪一頁
        private final class ReselectTap: UITapGestureRecognizer, UIGestureRecognizerDelegate {
            weak var controller: UITabBarController?
            var startIndex = -1
            override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
                startIndex = controller?.selectedIndex ?? -1
                super.touchesBegan(touches, with: event)
            }
            func gestureRecognizer(_ gesture: UIGestureRecognizer,
                                   shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool { true }
        }

        private func installReselect() {
            guard let controller = Self.findTabBarController(view.window?.rootViewController),
                  reselectBar !== controller.tabBar else { return }
            let tap = ReselectTap(target: self, action: #selector(tapped(_:)))
            tap.controller = controller
            tap.cancelsTouchesInView = false
            tap.delaysTouchesEnded = false
            tap.delegate = tap
            controller.tabBar.addGestureRecognizer(tap)
            reselectBar = controller.tabBar
        }

        @objc private func tapped(_ tap: UITapGestureRecognizer) {
            guard tap.state == .ended, let tap = tap as? ReselectTap, let controller = tap.controller else { return }
            let start = tap.startIndex
            // 系統換分頁比放開手指晚一拍：下一輪再比，沒換才算「再點一次」
            DispatchQueue.main.async {
                guard controller.selectedIndex == start, RootTab.allCases.indices.contains(start) else { return }
                NotificationCenter.default.post(name: .tabReselected, object: RootTab.allCases[start])
            }
        }

        // MARK: 找系統的 view

        private static func findTabBarController(_ controller: UIViewController?) -> UITabBarController? {
            guard let controller else { return nil }
            if let found = controller as? UITabBarController { return found }
            for child in controller.children { if let found = findTabBarController(child) { return found } }
            return nil
        }

        /// 按住時會長大的是裡面這一層：框畫在外層會留在原地，或被放大的玻璃蓋掉
        private static func glass(in view: UIView) -> UIView {
            func find(_ view: UIView) -> UIView? {
                if String(describing: type(of: view)).contains("TabBarItemPlatterView") { return view }
                for sub in view.subviews { if let found = find(sub) { return found } }
                return nil
            }
            return find(view) ?? view
        }

        /// 分頁列的玻璃底座：浮動列裡包著 _UITabBarExpansionPlatterContainer 的玻璃；
        /// 沒有的話是 UITabBar 底下最寬的子視圖。都找不到就不畫框，分頁列照樣能用
        private static func findPlatter(in root: UIView) -> UIView? {
            var found: UIView?
            func walk(_ view: UIView) {
                if found != nil { return }
                if String(describing: type(of: view)).contains("TabBarExpansionPlatterContainer") {
                    var up = view.superview
                    while let current = up, !String(describing: type(of: current)).contains("GlassInteraction") { up = current.superview }
                    found = up ?? view
                    return
                }
                if let bar = view as? UITabBar, !bar.isHidden, bar.alpha > 0 {
                    let wide = bar.subviews.filter { $0.bounds.width > bar.bounds.width * 0.4 && $0.bounds.height >= 44 }
                        .max { $0.bounds.width < $1.bounds.width }
                    if let wide { found = wide; return }
                }
                view.subviews.forEach(walk)
            }
            walk(root)
            return found
        }
    }
}
