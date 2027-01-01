// 公告時間軸、單則公告、公告內頁，以及打開校網原文的 Safari。版面照 JuanGo：
//   - 時間軸照「字庫」：大標題、搜尋框，下面依日期分組，同一天的公告在同一張卡片裡，一則一列
//   - 右上角膠囊：「捲動到」選單（上次讀到的地方／最上面）、重新整理。再點一次分頁也會捲回最上面
//   - 長按一則公告跳出選單：閱讀原文、複製連結、分享（RowMenu.swift）
//   - 最後看的那則左邊有主色的短條，回來時知道看到哪裡
//   - 內頁照單字頁：大標題、日期、標籤、細線，下面一段一段的小標題加卡片；往左滑換到上面那則（比較新的）

import SafariServices
import SwiftUI

/// 公告時間軸，可以下拉更新。沒資料、載入中、載入失敗時顯示對應的提示。
struct NoticeTimeline: View {
    @Environment(NoticeStore.self) private var store
    @Environment(Router.self) private var router
    let filter: NoticeFilter
    /// 這個時間軸本身是哪個分頁；從「分類」打開的是 nil，左上角有返回鈕
    var tab: RootTab?

    @State private var query = ""
    @State private var scroller = ListScroller()
    @State private var jumps = 0                  // 選單點了幾次「上次讀到的地方」


    /// 這個時間軸的公告；有在搜尋就只留標題或內文符合的
    private var shown: [Notice] {
        let notices = store.notices(filter)
        let q = query.trimmingCharacters(in: .whitespaces)
        guard !q.isEmpty else { return notices }
        return notices.filter { $0.title.localizedCaseInsensitiveContains(q) || $0.content.localizedCaseInsensitiveContains(q) }
    }

    var body: some View {
        let visible = shown  // 每次重畫只篩選一次
        NavigationStack {
            ScrollViewReader { proxy in
                ScrollView {
                    // 每一則是清單裡獨立的一項，只排看得到的幾則。一天的公告又高又多，
                    // 整天做成一張卡片的話全部要一次畫完、再裁圓角，捲起來很卡
                    LazyVStack(alignment: .leading, spacing: 0) {
                        // 停班停課：打開 App 第一眼就看得到（只放在分頁的時間軸最上面）
                        if tab != nil { ClosureBanner().padding(.bottom, Self.gap) }
                        SearchRow(text: $query, prompt: L("搜尋標題和內文", "Search titles and text"))
                            .padding(.bottom, Self.gap)
                        if visible.isEmpty { placeholder }
                        ForEach(NoticeDay.group(visible)) { day in
                            Text(day.label)
                                .font(.app(.subheadline, .semibold))
                                .foregroundStyle(Color.inkSecondary)
                                .accessibilityAddTraits(.isHeader)
                                .padding(.horizontal, 16)
                                .padding(.bottom, 6)
                            rows(day.notices, visible)
                        }
                    }
                    .pageContent()
                    .background(ScrollViewFinder(scroller: scroller))
                }
                .refreshable { await store.refresh() }
                .inkPage(scroller, tab: tab)
                // 打開公告、或在內頁往左滑換到上面那則時，時間軸把那則捲到中間：回到列表就看得到剛剛讀到哪。
                // 每個分頁各有一個時間軸，只有正在看的那個要捲
                .onChange(of: router.lastOpened) { _, id in
                    guard let id, router.article != nil, router.isCurrent(filter, tab: tab) else { return }
                    scroll(to: id, in: visible, proxy)
                }
                .onChange(of: jumps) {
                    if let id = router.lastOpened { scroll(to: id, in: visible, proxy) }
                }
                .scrollDismissesKeyboard(.immediately)  // 往下捲就收鍵盤，方便看結果
                .navigationTitle(store.title(filter))
            }
        }
        .inkBar {
            if tab == nil {
                CircleButton(icon: "chevron.left", label: L("返回", "Back")) { router.back() }
            }
        } trailing: {
            scrollMenu(visible)
        }
    }

    private static let gap: CGFloat = 18

    /// 一天的公告看起來是一張卡片，實際上每一則各畫自己那一段
    private func rows(_ notices: [Notice], _ visible: [Notice]) -> some View {
        ForEach(Array(notices.enumerated()), id: \.element.id) { index, notice in
            let first = index == 0, last = index == notices.count - 1
            VStack(spacing: 0) {
                if !first { Divider() }
                Button {
                    // 已經點進內頁（或正在過去）就不會再開一次；visible 讓內頁往左滑時知道上面那則是哪一則
                    guard router.menu == nil else { return }  // 剛長按打開選單，放開時不要換頁
                    router.open(notice, in: visible)
                } label: {
                    NoticeRow(notice: notice, marked: notice.id == router.lastOpened || notice.id == router.menu?.noticeID)
                }
                .buttonStyle(.press)
                // 長按：自己畫的選單（RowMenu.swift），不用系統的 contextMenu
                .modifier(RowMenuTrigger(notice: notice))
            }
            .padding(.horizontal, 16)
            .padding(.top, first ? 4 : 0)
            .padding(.bottom, last ? 4 : 0)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background { CardSlice(first: first, last: last) }
            .padding(.trailing, Ink.shift.width)
            .padding(.bottom, last ? Ink.shift.height + Self.gap : 0)
            .id(notice.id)
        }
    }

    /// 捲到一則公告（放在畫面中間）。還沒排出來的那段高度是估的，排出來以後再對準一次
    private func scroll(to id: Notice.ID, in visible: [Notice], _ proxy: ScrollViewProxy) {
        scroller.halt()
        guard visible.contains(where: { $0.id == id }) else { return }
        withAnimation(Router.animation) { proxy.scrollTo(id, anchor: .center) }
        Task {
            try? await Task.sleep(for: .milliseconds(400))
            withAnimation(Router.animation) { proxy.scrollTo(id, anchor: .center) }
        }
    }

    /// 右上角的膠囊：「捲動到」會從這顆膠囊展開成選單，旁邊是重新整理
    private func scrollMenu(_ visible: [Notice]) -> some View {
        MorphCapsule(header: L("捲動到", "Scroll To"), items: {
            [PopMenu.Item(title: L("上次讀到的地方", "Where I Left Off"), subtitle: L("回到剛剛看的那則", "Back to the last notice you read"),
                          icon: "arrow.turn.up.right", enabled: visible.contains { $0.id == router.lastOpened }) { jumps += 1 },
             PopMenu.Item(title: L("最上面", "Top"), subtitle: L("回到最新的公告", "Back to the newest notice"),
                          icon: "arrow.up.to.line") { scroller.scrollToTop() }]
        }) { press in
            HStack(spacing: 4) {
                BarIcon("arrow.up.arrow.down").modifier(press).accessibilityLabel(L("捲動到", "Scroll To"))
                RefreshButton()
            }
            .buttonStyle(.press)
            .frame(height: Ink.control)
        }
    }

    @ViewBuilder private var placeholder: some View {
        if !AppSettings.shared.school.hasData {
            EmptyState(title: L("沒有選學校", "No School Selected"), icon: "building.columns",
                       message: L("到設定選一間學校，就能看那間的公告", "Pick a school in Settings to see its notices")) { EmptyView() }
        } else if store.data == nil && store.isLoading {
            ProgressView(L("載入公告中…", "Loading notices…"))
                .font(.app(.subheadline))
                .frame(maxWidth: .infinity)
                .padding(.top, 60)
        } else if store.data == nil, let error = store.errorMessage {
            EmptyState(title: L("無法載入公告", "Can’t Load Notices"), icon: "wifi.slash", message: error) {
                Button(L("重試", "Retry")) { Task { await store.refresh() } }
                    .buttonStyle(PillButtonStyle(prominent: true, compact: true))
            }
        } else if store.data != nil {
            if query.trimmingCharacters(in: .whitespaces).isEmpty {
                EmptyState(title: emptyTitle, icon: "tray", message: emptyMessage)
            } else {
                EmptyState(title: L("找不到「\(query)」", "No Results for “\(query)”"), icon: "magnifyingglass",
                           message: L("換個關鍵字試試", "Try another keyword"))
            }
        }
    }

    private var emptyTitle: String {
        filter == .mine && store.subscribed.isEmpty ? L("還沒有訂閱任何類別", "No Subscriptions Yet") : L("沒有符合的公告", "No Matching Notices")
    }

    private var emptyMessage: String {
        filter == .mine ? L("到設定打開想看的類別", "Turn on categories in Settings") : L("下拉可以重新整理", "Pull down to refresh")
    }
}

/// 右上角的重新整理按鈕，載入中會變成轉圈圈
struct RefreshButton: View {
    @Environment(NoticeStore.self) private var store
    @State private var finishing = false  // 更新完了，箭頭還在轉最後那一圈

    /// 更新中、還有轉完最後那一圈之前都不能按
    private var locked: Bool { store.isLoading || finishing }

    var body: some View {
        Button {
            Task { await store.refresh() }
        } label: {
            // 更新中箭頭一直轉，更新完轉完這一圈再停；停好了才解鎖
            SpinningArrow(spinning: store.isLoading, dimmed: locked) { finishing = false }
                // 轉的時候要繞圓心，圓心擺正中間整顆就偏高（箭頭尖往上凸）：往下挪回來，跟旁邊的圖示對齊
                .offset(y: 2)
                .frame(width: Ink.control, height: Ink.control)
                .contentShape(.rect)
        }
        // 不能按的時候不收觸控，箭頭自己變淡（照樣在轉）
        .allowsHitTesting(!locked)
        .onChange(of: store.isLoading) { _, loading in
            if loading { finishing = true }  // 開始轉就鎖住，等箭頭說轉完了才解開
        }
        .accessibilityLabel(L("重新整理", "Refresh"))
    }
}

/// 重新整理的箭頭。轉動交給 Core Animation（在系統的繪圖程序裡跑），不是 SwiftUI 每一格去算：
/// 更新的時候 App 正忙著下載、解析公告，SwiftUI 的動畫會跟著卡、抽動。
/// 轉圈的動畫不在主執行緒上跑，載入時才不會卡住
struct SpinningArrow: UIViewRepresentable {
    var spinning: Bool
    var dimmed = false
    /// 停下來時轉完最後那一圈的時候呼叫
    var onStopped: () -> Void = {}

    func makeUIView(context: Context) -> UIImageView {
        let view = UIImageView(image: Self.centered(Self.symbol))
        view.tintColor = UIColor(Color.brand)
        view.contentMode = .center
        view.setContentHuggingPriority(.required, for: .horizontal)
        view.setContentHuggingPriority(.required, for: .vertical)
        return view
    }

    /// 要繞「圓圈」的中心轉，不是整張圖的中心：箭頭尖凸在右上角，圖案外框的中心比圓心高。
    /// 在電腦上把 arrow.clockwise 畫出來逐點量過：圓心在圖片寬 49.5%、高 57.6% 的地方。
    /// 重新畫一張正方形的圖，讓圓心剛好在正中間，轉起來就在原地
    private static let symbol = UIImage(systemName: "arrow.clockwise",
                                        withConfiguration: UIImage.SymbolConfiguration(textStyle: .title3))

    private static func centered(_ image: UIImage?) -> UIImage? {
        guard let image else { return nil }
        let w = image.size.width, h = image.size.height
        let cx = w * 0.495, cy = h * 0.576
        let half = max(cx, w - cx, cy, h - cy)
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: half * 2, height: half * 2))
        let drawn = renderer.image { _ in
            image.draw(at: CGPoint(x: half - cx, y: half - cy))
        }
        return drawn.withRenderingMode(.alwaysTemplate)
    }

    func updateUIView(_ view: UIImageView, context: Context) {
        // 更新中變淡，看得出來現在不能按
        let tint = UIColor(dimmed ? Color.inkTertiary : Color.brand)
        if view.tintColor != tint {
            UIView.transition(with: view, duration: 0.2, options: .transitionCrossDissolve) { view.tintColor = tint }
        }
        let layer = view.layer
        let key = "spin"
        if spinning {
            guard layer.animation(forKey: key) == nil else { return }
            let spin = CABasicAnimation(keyPath: "transform.rotation.z")
            spin.fromValue = 0
            spin.toValue = 2 * Double.pi
            spin.duration = 0.9
            spin.repeatCount = .infinity
            layer.add(spin, forKey: key)
        } else if layer.animation(forKey: key) != nil {
            // 不要一下跳回原位：從現在的角度轉完這一圈，慢慢停下來
            let angle = (layer.presentation()?.value(forKeyPath: "transform.rotation.z") as? Double) ?? 0
            let current = angle < 0 ? angle + 2 * .pi : angle
            layer.removeAnimation(forKey: key)
            let finish = CABasicAnimation(keyPath: "transform.rotation.z")
            finish.fromValue = current
            finish.toValue = 2 * Double.pi
            finish.duration = max(0.15, (2 * .pi - current) / (2 * .pi) * 0.9 * 1.4)
            finish.timingFunction = CAMediaTimingFunction(name: .easeOut)
            let stopped = onStopped
            CATransaction.begin()
            CATransaction.setCompletionBlock { stopped() }
            layer.add(finish, forKey: "finish")
            CATransaction.commit()
        } else if layer.animation(forKey: "finish") == nil {
            // 已經沒在轉（例如 App 到背景時系統把動畫拿掉了，收不到轉完的通知）：直接解鎖，按鈕才不會一直鎖著
            let stopped = onStopped
            DispatchQueue.main.async { stopped() }
        }
    }
}

/// 卡片的一段：跟 outlinedHardShadow 一樣的底色、墨線和硬陰影，只有頭尾兩段有圓角。
/// 用畫布畫一次，不裁圖層
private struct CardSlice: View {
    let first: Bool, last: Bool

    var body: some View {
        // 右邊和最後一段的下面多留陰影的位置
        let right = Ink.shift.width, below = last ? Ink.shift.height : 0
        Canvas { context, size in
            let over = Ink.card * 2
            // 不是頭尾的那一邊把圓角推到畫布外面
            let top = first ? 0 : -over
            let bottom = size.height - below + (last ? 0 : over)
            let box = CGRect(x: 0, y: top, width: size.width - right, height: bottom - top)
            let shape = RoundedRectangle(cornerRadius: Ink.card, style: .continuous)
            context.fill(shape.path(in: box.offsetBy(dx: Ink.shift.width, dy: Ink.shift.height)), with: .color(.inkShadow))
            context.fill(shape.path(in: box), with: .color(.cardFill))
            context.stroke(shape.path(in: box.insetBy(dx: Ink.line / 2, dy: Ink.line / 2)), with: .color(.inkOutline), lineWidth: Ink.line)
        }
        .padding(.trailing, -right)
        .padding(.bottom, -below)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// 同一天的公告
private struct NoticeDay: Identifiable {
    let id: String
    var notices: [Notice]
    var label: String { Notice.dayLabel(id) }

    static func group(_ notices: [Notice]) -> [NoticeDay] {
        var days: [NoticeDay] = [], index: [String: Int] = [:]
        for notice in notices {
            if let i = index[notice.day] {
                days[i].notices.append(notice)
            } else {
                index[notice.day] = days.count
                days.append(NoticeDay(id: notice.day, notices: [notice]))
            }
        }
        return days
    }
}

/// 卡片裡的一則公告：來源頭像、名稱、分類、時間，下面標題和摘要最多各四行，有圖就放圖
struct NoticeRow: View {
    let notice: Notice
    var marked = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 12) {
                SourceAvatar(source: notice.source, size: 44)
                VStack(alignment: .leading, spacing: 1) {
                    Text(TagName.display(SourceStyle.name(notice.source)))
                        .font(.app(.headline))
                        .foregroundStyle(Color.ink)
                    Text(subtitle)
                        .font(.app(.subheadline, .medium))
                        .foregroundStyle(Color.inkTertiary)
                        .lineLimit(1)
                }
                .padding(.top, 2)
                Spacer(minLength: 8)
                Text(notice.relativeTime)
                    .font(.app(.subheadline, .medium))
                    .foregroundStyle(Color.inkTertiary)
                    .padding(.top, 2)
            }

            VStack(alignment: .leading, spacing: 4) {
                Text(notice.title)
                    .font(.app(.headline))
                    .foregroundStyle(notice.isUrgent ? Color.urgent : Color.ink)
                    .lineLimit(4)
                if !notice.summary.isEmpty {
                    Text(notice.summary)
                        .font(.app(.body, .medium))
                        .foregroundStyle(Color.inkSecondary)
                        .lineLimit(4)
                }
            }
            .multilineTextAlignment(.leading)

            if let url = notice.imageURL {
                NoticeImage(url: url, cropTall: true)
            }
        }
        // 跟學生無關的公告整則淡一點
        .opacity(notice.forStudents ? 1 : 0.5)
        .padding(.vertical, 14)
        .frame(maxWidth: .infinity, alignment: .leading)
        // 最後看的、長按中的那一則：左邊亮起主色短條
        .overlay(alignment: .leading) {
            if marked {
                Capsule().fill(Color.brand).frame(width: 4).padding(.vertical, 14).offset(x: -10).accessibilityHidden(true)
            }
        }
        .contentShape(.rect)
    }

    /// 頭像旁邊第二行：分類，例如「教務 · #考試」；沒有分類就寫學校名稱
    private var subtitle: String {
        var parts = notice.tags.map(TagName.displayTag)
        if notice.isUrgent { parts.insert(L("緊急", "Urgent"), at: 0) }
        if !notice.forStudents { parts.append(L("跟學生無關", "Not for students")) }
        return parts.isEmpty ? AppSettings.shared.school.displayName : parts.joined(separator: " · ")
    }
}

/// 公告內頁的一則。每一則有自己的 NavigationStack 和工具列，工具列跟著那一頁一起滑。
/// 往左滑換到時間軸上面那則（比較新的）、往右滑回時間軸，都由 PageStack 處理：
/// 拉進來的那則跟其他頁面是同一排（不是包在這一頁裡面），
/// 兩層頁面疊在一起裁圓角的話，拉進來那則的內文不會畫出來
struct NoticeDetailView: View {
    @Environment(Router.self) private var router
    let notice: Notice

    var body: some View {
        NavigationStack {
            NoticeArticle(notice: notice)
                .equatable()  // 拉的時候每一格畫面都會重畫，內文沒變就不用重排
                .paperBackground()
                .navigationBarTitleDisplayMode(.inline)  // 標題在內文裡，導覽列不用留大標題的空間
                .toolbar(removing: .title)
                .toolbar {
                    // 看不見的項目：工具列整個空掉的話，系統就不畫捲動時上緣的模糊，內文會直接疊在狀態列上
                    ToolbarItem(placement: .topBarLeading) {
                        Color.clear.frame(width: 1, height: 44).accessibilityHidden(true)
                    }
                    .sharedBackgroundVisibility(.hidden)
                }
        }
        .inkBar {
            CircleButton(icon: "chevron.left", label: L("返回", "Back")) { router.back() }
        } trailing: {
            if let url = notice.webURL {
                BarCapsule {
                    Button { SafariPage.open(url) } label: { BarIcon("safari") }
                        .accessibilityLabel(L("閱讀原文", "Open Original"))
                    ShareLink(item: url) { BarIcon("square.and.arrow.up") }
                        .accessibilityLabel(L("分享", "Share"))
                }
            }
        }
    }
}

/// 一則公告的內文：內頁裡上下捲動的那一頁
private struct NoticeArticle: View, Equatable {
    let notice: Notice

    var body: some View {
        let paragraphs = notice.content.split(separator: "\n").map(String.init)
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                VStack(alignment: .leading, spacing: 10) {
                    Text(notice.title)
                        .font(.app(.title, .bold))
                        .foregroundStyle(notice.isUrgent ? Color.urgent : Color.ink)
                        .fixedSize(horizontal: false, vertical: true)

                    VStack(alignment: .leading, spacing: 2) {
                        Text(notice.longDate)
                        // 學校 · 分類，有處室（北一女、成功、中山）再加處室
                        Text(([AppSettings.shared.school.displayName, TagName.display(SourceStyle.name(notice.source)), notice.dept]
                            .filter { !$0.isEmpty }).joined(separator: " · "))
                    }
                    .font(.app(.subheadline))
                    .foregroundStyle(Color.inkSecondary)

                    if !notice.tags.isEmpty {
                        // 點分類／主題直接跳到那一類的時間軸
                        FlowLayout(spacing: 6, lineSpacing: 6) {
                            ForEach(notice.tags, id: \.self) { TagLink(tag: $0) }
                        }
                    }
                    Divider().padding(.vertical, 4)
                }

                if !NoticeAgent.candidates(for: notice).isEmpty { AgentSection(notice: notice) }

                if !paragraphs.isEmpty || notice.imageURL != nil {
                    ArticleSection(title: L("內文", "Notice")) {
                        VStack(alignment: .leading, spacing: 14) {
                            if let imageURL = notice.imageURL { NoticeImage(url: imageURL) }
                            ForEach(Array(paragraphs.enumerated()), id: \.offset) { _, paragraph in
                                Text(Linkify.attributed(paragraph))  // 內文裡的網址變成可以點的連結
                            }
                        }
                        .font(.app(.body))
                        .foregroundStyle(Color.ink)
                        .lineSpacing(5)
                        .textSelection(.enabled)
                    }
                }

                // 校網內頁的附件（PDF 每頁直接放上來）和參考網站。
                // 五間學校的內頁格式都看得懂（ExtrasLoader.supports）
                if ExtrasLoader.supports(notice.url) {
                    NoticeExtrasView(pageURL: notice.url)
                }
            }
            // 撐滿整個寬度、靠左：不然內容短的公告整塊比較窄，會被捲動區置中，每則左右留的空不一樣
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, Ink.page)
            .padding(.top, 18)
            .padding(.bottom, 30)
        }
        // 內文捲到導覽列底下時，越往上越模糊（iOS 26 的捲動邊緣效果）
        .scrollEdgeEffectStyle(.soft, for: .top)
        // 內文連結用 App 裡的 Safari 打開（跟「閱讀原文」一樣），不要跳出 App
        .environment(\.openURL, OpenURLAction { url in
            guard ["http", "https"].contains(url.scheme?.lowercased()) else { return .systemAction }
            SafariPage.open(url)
            return .handled
        })
    }
}

/// 內頁的分類／主題標籤：點了跳到那一類的時間軸
private struct TagLink: View {
    @Environment(Router.self) private var router
    let tag: String

    var body: some View {
        Button {
            // tags 裡主題前面有 #，篩選用的名稱不含 #
            router.jump(to: .tag(tag.hasPrefix("#") ? String(tag.dropFirst()) : tag))
        } label: {
            DetailTag(text: TagName.displayTag(tag)).contentShape(.rect.inset(by: -8))
        }
        .buttonStyle(.press)
        .accessibilityHint(L("打開這一類的公告", "Show notices in this category"))
    }
}

/// 把文字裡的網址變成連結
enum Linkify {
    private static let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue)

    @MainActor static func attributed(_ text: String) -> AttributedString {
        var result = AttributedString(text)
        guard let detector, text.contains(".") else { return result }
        let ns = text as NSString
        for match in detector.matches(in: text, range: NSRange(location: 0, length: ns.length)) {
            // 網址後面緊接著中文時，偵測有時會把中文也算進去：只留到第一個非 ASCII 字元
            var raw = ns.substring(with: match.range)
            if let cut = raw.firstIndex(where: { !$0.isASCII }) { raw = String(raw[..<cut]) }
            while let last = raw.last, ".,;:)）".contains(last) { raw.removeLast() }
            guard !raw.isEmpty, let start = Range(NSRange(location: match.range.location, length: (raw as NSString).length), in: text),
                  let range = Range(start, in: result) else { continue }
            let url = raw.contains("://") || raw.hasPrefix("mailto:") ? URL(string: raw) : URL(string: "https://" + raw)
            guard let url else { continue }
            result[range].link = url
            result[range].foregroundColor = Color.brand
        }
        return result
    }
}

/// 在 App 裡用 Safari 打開校網原文。
/// 原文是公告內頁的下一層，從右邊推進來，不是從下面彈出來的卡片；
/// 看完按左上角，或從螢幕左邊緣往右滑，就回到公告。
enum SafariPage {
    static func open(_ url: URL) {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let scene = scenes.first { $0.activationState == .foregroundActive } ?? scenes.first
        guard var top = scene?.keyWindow?.rootViewController else { return }
        while let presented = top.presentedViewController { top = presented }
        guard !(top is SFSafariViewController) else { return }  // 連點兩下不會開兩個
        let safari = SFSafariViewController(url: url)
        safari.preferredControlTintColor = UIColor(Color.brand)
        // 系統預設的開法就是從右邊推進來（跟換頁一樣），不要包成 sheet
        top.present(safari, animated: true)
    }
}

// MARK: - 捲動

/// 直接用 ScrollView 底下系統的捲動區，捲回大標題展開的最上面。
/// SwiftUI 的 proxy.scrollTo 只會捲到大標題縮小後的頂端
@MainActor final class ListScroller: NSObject {
    weak var scrollView: UIScrollView?
    /// 大標題完全展開、停在最上面時，上方的高度。大標題縮小後系統回報的高度比較小，
    /// 只捲到那裡的話大標題不會展開，所以要記住展開時的
    var restInset: CGFloat = 0

    private var link: CADisplayLink?
    private var start: CFTimeInterval = 0
    private var from: CGFloat = 0, last: CGFloat = 0
    private var eased: CGFloat = 0, easedAtFrom: CGFloat = 0

    /// 自己逐格捲（減速、不回彈），一次捲到大標題展開的最上面；手指一碰就停
    func scrollToTop() {
        guard let view = scrollView else { return }
        link?.invalidate()
        view.setContentOffset(view.contentOffset, animated: false)  // 先停下還在滑的慣性
        from = view.contentOffset.y
        last = from
        eased = 0
        easedAtFrom = 0
        guard from + max(restInset, view.adjustedContentInset.top) > 0.5 else { return }
        start = CACurrentMediaTime()
        let link = CADisplayLink(target: self, selector: #selector(tick))
        link.add(to: .main, forMode: .common)
        self.link = link
    }

    @objc private func tick() {
        guard let view = scrollView, !view.isTracking else { return stop() }
        let progress = min(1, (CACurrentMediaTime() - start) / 0.45)
        let e = 1 - pow(1 - CGFloat(progress), 3)
        let target = -max(restInset, view.adjustedContentInset.top)
        let now = view.contentOffset.y
        // 大標題展開時系統會自己移動一段：從那裡接著捲，不要拉回原本的路線
        if abs(now - last) > 0.5 { from = now; easedAtFrom = eased }
        view.contentOffset.y = easedAtFrom >= 1 ? target : from + (target - from) * (e - easedAtFrom) / (1 - easedAtFrom)
        last = view.contentOffset.y
        eased = e
        if progress >= 1 {
            stop()
            // 記住的高度如果是舊的，會多捲幾點：回到真正的最上面
            let rest = -view.adjustedContentInset.top
            if view.contentOffset.y < rest { view.contentOffset.y = rest }
        }
    }

    /// 停下自己的捲動和手指甩出去的慣性：還在滑的時候，proxy.scrollTo 會被蓋掉、看起來沒反應
    func halt() {
        stop()
        if let view = scrollView { view.setContentOffset(view.contentOffset, animated: false) }
    }

    private func stop() {
        link?.invalidate()
        link = nil
    }
}

/// 有大標題的一頁：頁底、停在最上面時不畫工具列的底、再點一次分頁捲回最上面
private struct InkPage: ViewModifier {
    let scroller: ListScroller
    let tab: RootTab?
    @State private var atTop = true
    @State private var settle: Task<Void, Never>?

    func body(content: Content) -> some View {
        content
            .paperBackground()
            .scrollEdgeEffectHidden(atTop, for: .top)
            .onScrollGeometryChange(for: [CGFloat].self) { [$0.contentInsets.top, $0.contentOffset.y] } action: { _, new in
                let distance = new[0] + new[1]
                if atTop != (distance <= 4) { atTop = distance <= 4 }
                // 停在最上面才算數；剛出現時高度會先跳一下再落定，穩定 0.4 秒才記
                guard abs(distance) < 1, new[0] > scroller.restInset, new[0] < 300 else { return }
                settle?.cancel()
                settle = Task {
                    try? await Task.sleep(for: .milliseconds(400))
                    if !Task.isCancelled { scroller.restInset = max(scroller.restInset, new[0]) }
                }
            }
            .onReceive(NotificationCenter.default.publisher(for: .tabReselected)) { note in
                if let tab, note.object as? RootTab == tab { scroller.scrollToTop() }
            }
    }
}

extension View {
    func inkPage(_ scroller: ListScroller, tab: RootTab?) -> some View {
        modifier(InkPage(scroller: scroller, tab: tab))
    }
}

/// 放在捲動內容的背景裡：往上找到包住它的捲動區，記下來
struct ScrollViewFinder: UIViewRepresentable {
    let scroller: ListScroller

    func makeUIView(context: Context) -> Finder { Finder(scroller: scroller) }
    func updateUIView(_ view: Finder, context: Context) {}

    final class Finder: UIView {
        let scroller: ListScroller
        init(scroller: ListScroller) {
            self.scroller = scroller
            super.init(frame: .zero)
            isUserInteractionEnabled = false
        }
        required init?(coder: NSCoder) { fatalError() }

        override func didMoveToWindow() {
            super.didMoveToWindow()
            guard window != nil, scroller.scrollView == nil else { return }
            var view = superview
            while let current = view {
                if let scrollView = current as? UIScrollView {
                    scroller.scrollView = scrollView
                    return
                }
                view = current.superview
            }
        }
    }
}
