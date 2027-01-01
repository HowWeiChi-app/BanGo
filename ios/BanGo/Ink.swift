// 墨線元件，跟 JuanGo 同一套（Core.swift、Fonts.swift、Components.swift）：
//   - 卡片、按鈕、搜尋框：不透明的底色＋1.5pt 墨線外框＋右下角實心、不模糊的陰影
//   - 按下去整塊往陰影的方向沉、陰影收起來，放開再彈回來
//   - 卡片圓角 26；按鈕和搜尋框是膠囊，單顆圖示按鈕是 48pt 的圓
// 選單仍用系統的玻璃。

import SwiftUI

enum Ink {
    static let line: CGFloat = 1.5
    static let shift = CGSize(width: 1.5, height: 2)
    /// 卡片的圓角：iOS 26 清單分組的圓角
    static let card: CGFloat = 26
    /// 頁面內容左右留的空、區塊之間的距離
    static let page: CGFloat = 18
    static let gap: CGFloat = 20
    /// 工具列按鈕、搜尋框的高度
    static let control: CGFloat = 48
}

extension EnvironmentValues {
    /// 外層的 `.pressCard` 按鈕正被按著：outlinedHardShadow 看到就沉下去
    @Entry var cardPressed = false
}

// MARK: - 外框和陰影

private struct HardShadowBox: ViewModifier {
    let radius: CGFloat, fill: Color, border: Color?, lineWidth: CGFloat
    @Environment(\.cardPressed) private var pressed

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        content
            .environment(\.cardPressed, false)  // 只沉最外層這張，裡面的小卡不跟著動
            .opacity(pressed ? 0.72 : 1)
            .background(fill)
            .clipShape(shape)
            .overlay {
                shape.strokeBorder(border ?? .inkOutline, lineWidth: lineWidth).allowsHitTesting(false)
            }
            .offset(pressed ? Ink.shift : .zero)
            .background { shape.fill(Color.inkShadow).offset(Ink.shift) }
            // 陰影留在自己的範圍裡，外層才不會把它切掉
            .padding(.trailing, Ink.shift.width)
            .padding(.bottom, Ink.shift.height)
    }
}

extension View {
    /// 墨線外框＋硬邊陰影
    func outlinedHardShadow(radius: CGFloat = Ink.card, fill: Color? = nil,
                            border: Color? = nil, lineWidth: CGFloat = Ink.line) -> some View {
        modifier(HardShadowBox(radius: radius, fill: fill ?? .cardFill, border: border, lineWidth: lineWidth))
    }

    /// 頁面內容四邊留的空（JuanGo 每一頁都是這組數字）
    func pageContent() -> some View {
        padding(.horizontal, Ink.page).padding(.top, 8).padding(.bottom, 28)
    }

    /// 區塊卡片裡的一列：至少 48pt 高，圖示佔一樣寬，各列的字從同一條線開始
    func sectionRow() -> some View {
        padding(.vertical, 8)
            .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
            .labelStyle(SectionLabelStyle())
    }
}

struct SectionLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 14) {
            configuration.icon.foregroundStyle(Color.brand).frame(width: 24)
            configuration.title
        }
    }
}

/// 區塊卡片，可以帶標題和說明
struct SectionBox<Content: View>: View {
    var header: String?
    var footer: String?
    var verticalPadding: CGFloat = 4
    @ViewBuilder let content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let header {
                Text(header)
                    .font(.app(.subheadline, .semibold))
                    .foregroundStyle(Color.inkSecondary)
                    .accessibilityAddTraits(.isHeader)
                    .padding(.horizontal, 16)
            }
            VStack(alignment: .leading, spacing: 0) { content() }
                .padding(.horizontal, 16)
                .padding(.vertical, verticalPadding)
                .frame(maxWidth: .infinity, alignment: .leading)
                .outlinedHardShadow()
            if let footer {
                Text(footer)
                    .font(.app(.footnote))
                    .foregroundStyle(Color.inkSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 16)
            }
        }
    }
}

/// 內頁的一段：小標題，下面一張卡片（JuanGo 單字頁的 section）
struct ArticleSection<Content: View>: View {
    let title: String
    @ViewBuilder let content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(.app(.subheadline, .bold)).foregroundStyle(Color.ink).accessibilityAddTraits(.isHeader)
            VStack(alignment: .leading, spacing: 0) { content() }
                .padding(18)
                .frame(maxWidth: .infinity, alignment: .leading)
                .outlinedHardShadow()
        }
    }
}

/// 卡片裡兩列之間的細線，從文字那邊開始
struct RowDivider: View {
    var inset: CGFloat = 38
    var body: some View { Divider().padding(.leading, inset) }
}

// MARK: - 按下去的樣子

/// 按下馬上有反應，放開後至少再留 0.12 秒：輕點一下也看得到
struct PressHold<Content: View>: View {
    let isPressed: Bool
    @ViewBuilder let content: (_ lit: Bool) -> Content
    @State private var held = false
    @State private var since = Date.distantPast

    var body: some View {
        let lit = isPressed || held
        content(lit)
            .animation(.snappy(duration: isPressed ? 0.05 : 0.12), value: lit)
            .onChange(of: isPressed) { _, now in
                if now {
                    since = .now
                    held = true
                } else if held {
                    let began = since
                    Task { @MainActor in
                        try? await Task.sleep(for: .seconds(max(0, 0.12 - Date.now.timeIntervalSince(began))))
                        if since == began { held = false }
                    }
                }
            }
    }
}

/// 沒有自己外框的按鈕按下時變淡；`card` 給本身是墨線卡片的按鈕，整張沉進陰影
struct PressStyle: ButtonStyle {
    var card = false
    @Environment(\.isEnabled) private var enabled

    func makeBody(configuration: Configuration) -> some View {
        PressHold(isPressed: configuration.isPressed) { lit in
            configuration.label
                .environment(\.cardPressed, card && lit)
                .opacity(!enabled ? 0.4 : lit && !card ? 0.72 : 1)
        }
    }
}

extension ButtonStyle where Self == PressStyle {
    static var press: PressStyle { PressStyle() }
    static var pressCard: PressStyle { PressStyle(card: true) }
}

/// 膠囊按鈕。prominent 是主色底，給最主要的動作；compact 是跟著文字寬度的小顆
struct PillButtonStyle: ButtonStyle {
    var prominent = false
    var compact = false
    var height: CGFloat? = nil
    @Environment(\.isEnabled) private var enabled

    func makeBody(configuration: Configuration) -> some View {
        let height: CGFloat = self.height ?? (compact ? 36 : 50)
        PressHold(isPressed: configuration.isPressed) { lit in
            configuration.label
                .font(.app(compact ? .subheadline : .headline, .semibold))
                .lineLimit(1)
                .foregroundStyle(prominent ? Color.onBrand : Color.brand)
                .padding(.horizontal, compact ? 14 : 12)
                .frame(maxWidth: compact ? nil : .infinity, minHeight: height)
                .outlinedHardShadow(radius: height / 2, fill: prominent ? .brand : nil)
                .environment(\.cardPressed, lit)
                .contentShape(.capsule)
        }
        .opacity(enabled ? 1 : 0.4)
    }
}

// MARK: - 工具列

/// 工具列上的一顆圓鈕（返回、關閉搜尋）
struct CircleButton: View {
    let icon: String
    let label: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            BarIcon(icon, font: icon == "chevron.left" || icon == "xmark" ? .app(.body, .medium) : .app(.title3))
                .outlinedHardShadow(radius: Ink.control / 2)
        }
        .buttonStyle(.pressCard)
        .accessibilityLabel(label)
    }
}

/// 工具列圖示：48×48 的點擊範圍，主色
struct BarIcon: View {
    let name: String
    let font: Font?
    init(_ name: String, font: Font? = nil) { self.name = name; self.font = font }

    var body: some View {
        Image(systemName: name)
            .font(font ?? .app(.title3))
            .foregroundStyle(Color.brand)
            .frame(width: Ink.control, height: Ink.control)
            .contentShape(.rect)
    }
}

/// 工具列右邊的膠囊，裡面放一到幾顆按鈕
struct BarCapsule<Content: View>: View {
    @ViewBuilder let content: () -> Content

    var body: some View {
        HStack(spacing: 4) { content() }
            .buttonStyle(.press)
            .frame(height: Ink.control)
            .outlinedHardShadow(radius: Ink.control / 2)
    }
}

extension View {
    /// 工具列的按鈕：疊在 NavigationStack 最上面、導覽列那一排的位置。
    /// 不放進系統的工具列：系統會再包一層玻璃，陰影也會被切掉。標題仍是系統的
    func inkBar<Leading: View, Trailing: View>(@ViewBuilder leading: () -> Leading = { EmptyView() },
                                               @ViewBuilder trailing: () -> Trailing) -> some View {
        modifier(InkBar(leading: leading(), trailing: trailing()))
    }
}

/// 跟捲字的自製工具列一樣，對齊系統導覽列的頂端再往下 2：分頁上就是安全區域頂端，
/// sheet 裡的導覽列比 sheet 頂端低一截，按鈕也跟著往下
private struct InkBar<Leading: View, Trailing: View>: ViewModifier {
    let leading: Leading
    let trailing: Trailing
    @State private var navTop: CGFloat = 0
    @Environment(Router.self) private var router: Router?

    func body(content: Content) -> some View {
        content.overlay(alignment: .top) {
            // 兩層要自己指定靠上：直接疊的話工具列會被放到畫面中間
            ZStack(alignment: .top) {
                // 右上角的膠囊展開著：整頁蓋一層看不見的，手指一碰到就收
                if let close = router?.closeMorph {
                    Color.black.opacity(0.001)
                        .ignoresSafeArea()
                        .gesture(DragGesture(minimumDistance: 0).onChanged { _ in close() })
                        .accessibilityLabel(L("關閉選單", "Close Menu"))
                        .accessibilityAddTraits(.isButton)
                        .accessibilityAction { close() }
                }
                HStack(alignment: .top, spacing: 0) {
                    leading
                    Spacer(minLength: 0)
                    trailing
                }
                // 右邊多 1.5 是陰影的寬度（跟捲字一樣）
                .padding(.leading, 16)
                .padding(.trailing, 16 + Ink.shift.width)
                .padding(.top, max(navTop + 2, 2))
                .background(alignment: .top) { NavBarProbe(top: $navTop).frame(height: 1).allowsHitTesting(false) }
            }
        }
    }
}

/// 量出同一個畫面裡系統導覽列的頂端，比自己低多少（自己在安全區域頂端）
private struct NavBarProbe: UIViewRepresentable {
    @Binding var top: CGFloat

    func makeUIView(context: Context) -> Probe {
        let probe = Probe()
        probe.report = { value in if abs(top - value) > 0.5 { top = value } }
        return probe
    }

    func updateUIView(_ probe: Probe, context: Context) {
        probe.report = { value in if abs(top - value) > 0.5 { top = value } }
    }

    final class Probe: UIView {
        var report: (CGFloat) -> Void = { _ in }

        override init(frame: CGRect) {
            super.init(frame: frame)
            isUserInteractionEnabled = false
        }
        required init?(coder: NSCoder) { fatalError() }

        override func didMoveToWindow() {
            super.didMoveToWindow()
            measure()
        }

        override func layoutSubviews() {
            super.layoutSubviews()
            measure()
        }

        private func measure() {
            guard window != nil else { return }
            DispatchQueue.main.async { [weak self] in
                guard let self, let window = self.window else { return }
                // 往上找到包住自己的畫面，在裡面找橫向跟自己重疊最多的導覽列（換頁時會有好幾層疊著）
                var responder: UIResponder? = self
                var controller: UIViewController?
                while let next = responder?.next {
                    if let vc = next as? UIViewController { controller = vc; break }
                    responder = next
                }
                guard let root = controller?.view else { return }
                let mine = self.convert(self.bounds, to: window)
                var best: (overlap: CGFloat, top: CGFloat)?
                func search(_ view: UIView) {
                    if let bar = view as? UINavigationBar, !bar.isHidden, bar.window != nil {
                        let frame = bar.convert(bar.bounds, to: window)
                        let overlap = min(frame.maxX, mine.maxX) - max(frame.minX, mine.minX)
                        if overlap > 0, overlap > (best?.overlap ?? 0) { best = (overlap, frame.minY - mine.minY) }
                        return
                    }
                    view.subviews.forEach(search)
                }
                search(root)
                if let best, best.top >= 0, best.top < 80 { self.report(best.top) }
            }
        }
    }
}

// MARK: - 搜尋

/// 搜尋框：放在清單第一列，跟著頁面一起捲。打字時右邊長出關閉鈕，按了清掉關鍵字、收鍵盤
struct SearchRow: View {
    @Binding var text: String
    let prompt: String
    @FocusState private var focused: Bool
    @State private var active = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass").foregroundStyle(Color.inkSecondary).accessibilityHidden(true)
                TextField(prompt, text: $text)
                    .focused($focused)
                    .submitLabel(.search)
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
                    .foregroundStyle(Color.ink)
            }
            .font(.app(.body))
            .padding(.horizontal, 16)
            .frame(maxWidth: .infinity, minHeight: Ink.control)
            .contentShape(.capsule)
            .onTapGesture { focused = true }  // 輸入框比膠囊矮，點到旁邊也要能打字
            .outlinedHardShadow(radius: Ink.control / 2)

            if active {
                CircleButton(icon: "xmark", label: L("關閉搜尋", "Close Search")) {
                    text = ""
                    focused = false
                }
                .transition(.scale(scale: 0.72).combined(with: .opacity))
            }
        }
        .onChange(of: focused || !text.isEmpty, initial: true) { _, now in
            withAnimation(reduceMotion ? nil : .spring(duration: 0.3, bounce: 0.14)) { active = now }
        }
    }
}

// MARK: - 小東西

/// 公告的分類小標籤：主色淡底、主色字
struct TagChip: View {
    let text: String
    var color: Color = .brand

    var body: some View {
        Text(text)
            .font(.app(.caption2, .bold))
            .foregroundStyle(color)
            .lineLimit(1)
            .fixedSize()
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(RoundedRectangle(cornerRadius: 5, style: .continuous).fill(color.opacity(0.12)))
    }
}

/// 內頁標題下面的標籤：主色淡底（JuanGo 單字頁的 detailTag）
struct DetailTag: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.app(.caption, .bold))
            .foregroundStyle(Color.brand)
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(RoundedRectangle(cornerRadius: Ink.card).fill(Color.brand.opacity(0.1)))
    }
}

/// 一排排下去，放不下就換行
nonisolated struct FlowLayout: Layout {
    var spacing: CGFloat = 6
    var lineSpacing: CGFloat = 6

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let maxWidth = proposal.width ?? .infinity
        var x: CGFloat = 0, y: CGFloat = 0, line: CGFloat = 0, widest: CGFloat = 0
        for view in subviews {
            let size = view.sizeThatFits(.unspecified)
            if x > 0 && x + size.width > maxWidth + 0.5 { y += line + lineSpacing; x = 0; line = 0 }
            x += size.width + spacing
            line = max(line, size.height)
            widest = max(widest, x - spacing)
        }
        return CGSize(width: proposal.width ?? widest, height: y + line)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX, y = bounds.minY, line: CGFloat = 0
        for view in subviews {
            let size = view.sizeThatFits(.unspecified)
            if x > bounds.minX && x + size.width > bounds.maxX + 0.5 { y += line + lineSpacing; x = bounds.minX; line = 0 }
            view.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
            x += size.width + spacing
            line = max(line, size.height)
        }
    }
}

/// 沒有內容、載入失敗時的提示：墨線圖章＋標題＋說明
struct EmptyState<Actions: View>: View {
    let title: String
    let icon: String
    var message: String?
    @ViewBuilder var actions: () -> Actions

    /// 跟 JuanGo 一樣：找不到、沒東西、做完了用圖章，其他是單純的大圖示
    private var stamped: Bool { ["magnifyingglass", "tray", "checkmark"].contains(icon) }

    var body: some View {
        VStack(spacing: 14) {
            Group {
                if stamped {
                    Image(systemName: icon)
                        .font(.system(size: 38, weight: .medium))
                        .foregroundStyle(Color.brand)
                        .frame(width: 86, height: 86)
                        .outlinedHardShadow(radius: 24, lineWidth: 2)
                } else {
                    Image(systemName: icon).font(.system(size: 44)).foregroundStyle(Color.inkSecondary).frame(width: 44, height: 44)
                }
            }
            .accessibilityHidden(true)
            Text(title).font(.app(.title3, .bold)).foregroundStyle(Color.ink)
            if let message {
                Text(message).font(.app(.subheadline)).foregroundStyle(Color.inkSecondary)
            }
            actions()
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity)
        .padding(.top, 60)
        .padding(.horizontal, 24)
    }
}

extension EmptyState where Actions == EmptyView {
    init(title: String, icon: String, message: String? = nil) {
        self.init(title: title, icon: icon, message: message) { EmptyView() }
    }
}
