// App 自己的選單，字體跟 App 一樣（照 JuanGo 的 AppMenu、AppMenuRow）：一張墨線卡片從按鈕長出來，點外面就收回去。
//   - 右上角的膠囊另外用 MorphCapsule.swift：膠囊本身長大成選單
//   - 設定裡選一個值的列：從那個值下面長出來，下面放不下就往上長
//   - 長按一則公告：貼著那一則，後面稍微壓暗；那一則不會浮起來，左邊亮起主色短條

import SwiftUI
import UIKit

/// 正在跳出來的選單：從哪裡長出來、有哪些項目
struct PopMenu {
    struct Item: Identifiable {
        let id = UUID()
        let title: String
        var subtitle: String?
        /// 做一件事的項目放圖示；選一個值的項目不放，選中的打勾
        var icon: String?
        var on = false
        var enabled = true
        let action: () -> Void
    }

    let frame: CGRect
    var header: String?
    /// 從左邊長（長按公告），不然靠右對齊按鈕
    var leading = false
    var dims = false
    /// 長按的是哪一則公告
    var noticeID: Notice.ID?
    /// 長按的那一項的畫面：浮起來，選單固定在它下面（放不下就在上面）
    var preview: UIImage?
    let items: [Item]
}

/// 點了跳出選單的按鈕（右上角的膠囊用 MorphCapsule，是膠囊本身長大）
struct PopMenuButton<Label: View>: View {
    var header: String?
    let items: () -> [PopMenu.Item]
    @ViewBuilder let label: () -> Label
    @Environment(Router.self) private var router
    @State private var reader = FrameReader.Box()

    var body: some View {
        Button {
            router.menu = PopMenu(frame: reader.frame, header: header, items: items())
        } label: {
            label().background(FrameReader(box: reader))
        }
    }
}

/// 設定裡選一個值的列：左邊名稱，右邊目前的值和上下箭頭，整列都能點（JuanGo 的 AppMenuPicker）
struct MenuPickerRow<Value: Hashable>: View {
    let title: String
    @Binding var selection: Value
    let options: [(value: Value, label: String)]
    @Environment(Router.self) private var router
    @State private var reader = FrameReader.Box()

    var body: some View {
        Button {
            router.menu = PopMenu(frame: reader.frame, items: options.map { option in
                PopMenu.Item(title: option.label, on: option.value == selection) { selection = option.value }
            })
        } label: {
            HStack(spacing: 12) {
                Text(title).foregroundStyle(Color.ink)
                Spacer(minLength: 0)
                HStack(spacing: 4) {
                    Text(options.first { $0.value == selection }?.label ?? "").lineLimit(1)
                    Image(systemName: "chevron.up.chevron.down").font(.app(.footnote, .medium)).accessibilityHidden(true)
                }
                .foregroundStyle(Color.secondary)
                .background(FrameReader(box: reader))
            }
            .font(.app(.body))
            .sectionRow()
            .contentShape(.rect)
        }
        .buttonStyle(.press)
        .accessibilityElement(children: .combine)
    }
}

/// 掛在每一則上：長按就打開選單
struct RowMenuTrigger: ViewModifier {
    let notice: Notice
    @Environment(Router.self) private var router
    /// 這一則在螢幕上的位置：長按那一刻才去問（FrameReader）。
    /// 不用 onGeometryChange 一直追：那樣捲動時每一格、每一則都要重算一次位置，捲動會卡
    @State private var reader = FrameReader.Box()

    func body(content: Content) -> some View {
        content
            .background(FrameReader(box: reader))
            // 用 simultaneousGesture：一則公告本身是按鈕，直接掛 onLongPressGesture 會被按鈕吃掉，長按沒反應。
            // 長按完放開時按鈕也會收到「點一下」，時間軸那邊看到選單開著就不換頁
            .simultaneousGesture(LongPressGesture(minimumDuration: 0.5).onEnded { _ in
                let frame = reader.frame.insetBy(dx: -10, dy: 0)
                router.menu = PopMenu(frame: frame, leading: true, dims: true, noticeID: notice.id, preview: reader.picture(of: frame), items: items)
            })
            .sensoryFeedback(.impact(weight: .medium), trigger: router.menu?.noticeID == notice.id) { _, open in open && AppSettings.shared.haptics }
    }

    private var items: [PopMenu.Item] {
        let url = notice.webURL
        return [
            .init(title: L("閱讀原文", "Open Original"), icon: "safari", enabled: url != nil) { if let url { SafariPage.open(url) } },
            .init(title: L("複製連結", "Copy Link"), icon: "link", enabled: url != nil) {
                UIPasteboard.general.url = url
                router.showToast(L("已複製連結", "Link Copied"))
            },
            .init(title: L("分享…", "Share…"), icon: "square.and.arrow.up", enabled: url != nil) { if let url { SharePage.open(url) } },
        ]
    }
}

/// 放在按鈕、公告後面的透明 UIView，要的時候才算出自己在螢幕上的位置
struct FrameReader: UIViewRepresentable {
    final class Box {
        weak var view: UIView?
        /// 在整個螢幕上的位置（跟 SwiftUI 的 .global 一樣）
        @MainActor var frame: CGRect {
            guard let view, let window = view.window else { return .zero }
            return view.convert(view.bounds, to: window.screen.coordinateSpace)
        }

        /// 現在畫面上這一塊長什麼樣（frame 是螢幕座標）
        @MainActor func picture(of frame: CGRect) -> UIImage? {
            guard let window = view?.window, !frame.isEmpty else { return nil }
            let local = window.convert(frame, from: window.screen.coordinateSpace)
            return UIGraphicsImageRenderer(size: local.size).image { _ in
                window.drawHierarchy(in: window.bounds.offsetBy(dx: -local.minX, dy: -local.minY), afterScreenUpdates: false)
            }
        }
    }

    let box: Box

    func makeUIView(context: Context) -> UIView {
        let view = UIView()
        view.isUserInteractionEnabled = false
        box.view = view
        return view
    }

    func updateUIView(_ view: UIView, context: Context) { box.view = view }
}

/// 選單那一層，蓋在整個 App 上面（跟放大圖片一樣）。照捲字的 LiquidMenuPanel：
///   - 一張墨線卡片（跟其他卡片同一套外框和硬陰影），從按鈕那一塊長大成選單
///   - 蓋住按鈕往下長，按鈕在右半邊就靠右對齊；下面放不下就往上（右上角的膠囊另外用 MorphCapsule）
///   - 長按公告：接在那一則下面、左緣對齊，放不下就在上面
///   - 打開後手指在選單上滑，經過的那一項亮起來，放開就選它
struct PopMenuLayer: View {
    @Environment(Router.self) private var router
    @State private var shown = false
    @State private var height: CGFloat = 0
    @State private var highlight: UUID?
    @State private var rows: [UUID: CGRect] = [:]
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private static let width: CGFloat = 260
    private static let space = "popMenuLayer"

    var body: some View {
        GeometryReader { geo in
            if let menu = router.menu {
                let insets = geo.safeAreaInsets
                // 按鈕的位置是整個螢幕的座標；這一層不一定從螢幕左上角開始（例如在設定頁那張 sheet 裡），換成這一層的座標
                let global = geo.frame(in: .global)
                let origin = CGPoint(x: global.minX - insets.leading, y: global.minY - insets.top)
                let screen = CGSize(width: geo.size.width + insets.leading + insets.trailing,
                                    height: geo.size.height + insets.top + insets.bottom)
                let safe = CGRect(x: insets.leading, y: insets.top, width: geo.size.width, height: geo.size.height).insetBy(dx: 12, dy: 8)
                let source = menu.frame.offsetBy(dx: -origin.x, dy: -origin.y)
                let panel = frame(menu, source: source, safe: safe)
                ZStack(alignment: .topLeading) {
                    Color.black.opacity(shown && menu.dims ? 0.4 : 0.001)
                        .contentShape(.rect)
                        // 手指一碰到選單外面就收（不用等放開）
                        .gesture(DragGesture(minimumDistance: 0).onChanged { _ in close() })
                        .accessibilityLabel(L("關閉選單", "Close Menu"))
                        .accessibilityAddTraits(.isButton)
                        .accessibilityAction { close() }
                    if let preview = menu.preview {
                        Image(uiImage: preview)
                            .clipShape(.rect(cornerRadius: 20))
                            .shadow(color: .black.opacity(shown ? 0.35 : 0), radius: 18, y: 8)
                            .scaleEffect(shown && !reduceMotion ? 1.03 : 1)
                            .offset(x: source.minX, y: source.minY)
                            .allowsHitTesting(false)
                            .accessibilityHidden(true)
                    }
                    card(menu, panel: panel, source: source)
                }
                .frame(width: screen.width, height: screen.height, alignment: .topLeading)
                .coordinateSpace(.named(Self.space))
                .ignoresSafeArea()
            }
        }
        .allowsHitTesting(router.menu != nil)  // 沒打開時不擋到下面的頁面
        .onChange(of: router.menu == nil) { _, closed in
            if closed { shown = false; height = 0; highlight = nil; rows = [:] }
        }
    }

    private func frame(_ menu: PopMenu, source: CGRect, safe: CGRect) -> CGRect {
        let width = min(Self.width, safe.width), h = min(height, safe.height)
        if menu.leading {
            let below = source.maxY + 10 + h <= safe.maxY
            let y = below ? source.maxY + 10 : max(safe.minY, source.minY - 10 - h)
            return CGRect(x: min(max(source.minX, safe.minX), safe.maxX - width), y: y, width: width, height: h)
        }
        var x = source.midX > safe.midX ? source.maxX - width : source.minX
        var y = source.minY + h <= safe.maxY ? source.minY : source.maxY - h
        x = min(max(x, safe.minX), safe.maxX - width)
        y = min(max(y, safe.minY), safe.maxY - h)
        return CGRect(x: x, y: y, width: width, height: h)
    }

    private func card(_ menu: PopMenu, panel: CGRect, source: CGRect) -> some View {
        let down = panel.midY >= source.midY
        // 長按公告時從貼著那一則的角長出來；其他從按鈕本身長出來
        let seed = menu.leading ? CGRect(x: panel.minX, y: down ? panel.minY : panel.maxY - 44, width: 44, height: 44) : source
        let open = shown || reduceMotion
        let frame = open ? panel : seed
        let corner = open ? 30 : min(30, min(seed.width, seed.height) / 2)
        let scrolls = height > panel.height + 1
        return ScrollView {
            items(menu)
                .padding(.vertical, 8)
                .frame(width: panel.width, alignment: .leading)
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { new in
                    let first = height == 0
                    withAnimation(first ? nil : .snappy) { height = new }
                    if first {
                        Haptic.light()
                        Task { withAnimation(.spring(duration: 0.42, bounce: 0.24)) { shown = true } }
                    }
                }
        }
        .scrollEdgeEffectHidden(true, for: .all)
        .scrollDisabled(!scrolls)
        .frame(width: panel.width, height: max(panel.height, 1))
        .opacity(shown ? 1 : 0)
        .blur(radius: open ? 0 : 10)
        .scaleEffect(open ? 1 : 0.7, anchor: down ? .top : .bottom)
        .frame(width: frame.width, height: frame.height, alignment: down ? .top : .bottom)
        .contentShape(.rect(cornerRadius: corner))
        .outlinedHardShadow(radius: corner, fill: .cardFill)
        .opacity(height == 0 || !shown ? 0 : 1)
        // 在選單裡滑動，經過的那一項亮起來，放開選它；內容要捲動時讓給捲動
        .highPriorityGesture(
            DragGesture(minimumDistance: 12, coordinateSpace: .named(Self.space))
                .onChanged { track($0.location) }
                .onEnded { release(menu, at: $0.location) },
            including: scrolls ? .subviews : .all
        )
        .offset(x: frame.minX, y: frame.minY)
        .accessibilityAddTraits(.isModal)
    }

    private func items(_ menu: PopMenu) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            if let header = menu.header {
                Text(header)
                    .font(.app(.footnote, .semibold))
                    .foregroundStyle(Color.inkSecondary)
                    .padding(.horizontal, 16)
                    .padding(.top, 2)
                    .padding(.bottom, 4)
                    .accessibilityAddTraits(.isHeader)
            }
            ForEach(menu.items) { item in
                Button { choose(item) } label: { PopMenuRow(item: item) }
                    .buttonStyle(.press)
                    .disabled(!item.enabled)
                    .accessibilityAddTraits(item.on ? .isSelected : [])
                    .background {
                        Capsule().fill(Color.primary.opacity(highlight == item.id ? 0.1 : 0)).padding(.horizontal, 8).padding(.vertical, 1)
                    }
                    .onGeometryChange(for: CGRect.self) { $0.frame(in: .named(Self.space)) } action: { rows[item.id] = $0 }
            }
        }
    }

    private func track(_ point: CGPoint) {
        let id = rows.first { $0.value.contains(point) }?.key
        guard id != highlight else { return }
        highlight = id
        if id != nil { Haptic.tick() }
    }

    private func release(_ menu: PopMenu, at point: CGPoint) {
        let id = rows.first { $0.value.contains(point) }?.key
        highlight = nil
        guard let item = menu.items.first(where: { $0.id == id }), item.enabled else { return }
        Haptic.light()
        choose(item)
    }

    /// 跟捲字一樣：選一個值（沒有圖示）馬上換；做一件事（有圖示）等選單收完
    private func choose(_ item: PopMenu.Item) {
        guard shown else { return }
        if item.icon == nil {
            item.action()
            close()
        } else {
            close(then: item.action)
        }
    }

    private func close(then action: (() -> Void)? = nil) {
        guard shown else { return }
        withAnimation(.spring(duration: 0.3, bounce: 0)) { shown = false } completion: {
            router.menu = nil
            action?()
        }
    }
}

/// 選單裡的一列：圖示（或打勾）、名稱、第二行說明
struct PopMenuRow: View {
    let item: PopMenu.Item

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: item.icon ?? "checkmark")
                .font(.app(.subheadline, .semibold))
                .opacity(item.icon != nil || item.on ? 1 : 0)
                .frame(width: 20)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(item.title).font(.app(.body))
                if let subtitle = item.subtitle {
                    Text(subtitle).font(.app(.caption)).foregroundStyle(Color.inkSecondary)
                }
            }
            Spacer(minLength: 0)
        }
        .foregroundStyle(Color.ink)
        .padding(.horizontal, 16)
        .padding(.vertical, 6)
        .frame(minHeight: 44)
        .contentShape(.rect)
    }
}

/// 系統的分享面板，從最上面那個畫面打開
enum SharePage {
    static func open(_ url: URL) {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let scene = scenes.first { $0.activationState == .foregroundActive } ?? scenes.first
        guard var top = scene?.keyWindow?.rootViewController else { return }
        while let presented = top.presentedViewController { top = presented }
        top.present(UIActivityViewController(activityItems: [url], applicationActivities: nil), animated: true)
    }
}

/// 畫面下方短暫出現的提示（例如「已複製連結」）：一顆墨線膠囊從下面浮上來，1.5 秒後收回去，同時輕震一下
struct ToastLayer: View {
    @Environment(Router.self) private var router

    var body: some View {
        VStack {
            if let text = router.toast {
                Label(text, systemImage: "checkmark.circle.fill")
                    .font(.app(.subheadline, .semibold))
                    .foregroundStyle(Color.ink)
                    .padding(.horizontal, 18)
                    .padding(.vertical, 12)
                    .outlinedHardShadow(radius: 24)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                    .id(text)
            }
        }
        // 放在下面：放上面會疊在工具列上
        .frame(maxHeight: .infinity, alignment: .bottom)
        .padding(.bottom, router.depth == 0 ? 76 : 12)  // 分頁列在的時候放在它上面
        .allowsHitTesting(false)
        .animation(.spring(duration: 0.35, bounce: 0.25), value: router.toast)
        .sensoryFeedback(.success, trigger: router.toast) { _, new in new != nil && AppSettings.shared.haptics }
    }
}
