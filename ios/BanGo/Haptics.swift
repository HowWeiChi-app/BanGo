// 震動回饋，全部走這裡：設定裡可以整個關掉（跟捲字一樣）

import SwiftUI
import UIKit

@MainActor enum Haptic {
    static func light() { if AppSettings.shared.haptics { UIImpactFeedbackGenerator(style: .light).impactOccurred() } }
    static func medium(_ intensity: CGFloat = 1) { if AppSettings.shared.haptics { UIImpactFeedbackGenerator(style: .medium).impactOccurred(intensity: intensity) } }
    static func tick() { if AppSettings.shared.haptics { UISelectionFeedbackGenerator().selectionChanged() } }
    static func success() { if AppSettings.shared.haptics { UINotificationFeedbackGenerator().notificationOccurred(.success) } }
}

extension View {
    /// 打勾、切換：勾起來是「完成」的震動，取消是輕輕一下
    func tickFeedback(_ on: Bool) -> some View {
        sensoryFeedback(trigger: on) { _, now in AppSettings.shared.haptics ? (now ? .success : .selection) : nil }
    }

    /// 選一個值
    func pickFeedback<V: Equatable>(_ value: V) -> some View {
        sensoryFeedback(trigger: value) { _, _ in AppSettings.shared.haptics ? .selection : nil }
    }

    /// 半高的 sheet 用不互動的玻璃（照捲字的 calmSheet）：系統預設的玻璃一碰就亮起一團光、整張跟著伸縮回彈。
    /// 換掉玻璃後系統不再替 sheet 鋪底，所以這裡一起鋪 App 的紙
    func calmSheet() -> some View {
        background(CalmSheet()).presentationBackground { PaperPage() }
    }
}

private struct CalmSheet: UIViewRepresentable {
    func makeUIView(context: Context) -> UIView { Hook() }
    func updateUIView(_ view: UIView, context: Context) { (view as? Hook)?.apply() }

    final class Hook: UIView {
        override init(frame: CGRect) { super.init(frame: frame); isUserInteractionEnabled = false }
        required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }
        override func didMoveToWindow() { super.didMoveToWindow(); apply() }
        // SwiftUI 換高度時會重建 detents，大小一變就再設一次
        override func layoutSubviews() { super.layoutSubviews(); apply() }

        func apply() {
            guard window != nil, #available(iOS 26.1, *) else { return }
            var next: UIResponder? = self
            while let r = next, !(r is UIViewController) { next = r.next }
            guard var vc = next as? UIViewController else { return }
            while let parent = vc.parent { vc = parent }
            guard vc.presentingViewController != nil, let sheet = vc.sheetPresentationController else { return }
            for detent in sheet.detents where detent.identifier != .large && detent.backgroundEffect == nil {
                let glass = UIGlassEffect(style: .regular)
                glass.isInteractive = false
                detent.backgroundEffect = glass
            }
        }
    }
}
