// 右上角會展開的膠囊，照捲字的 LiquidMorph：收起時是按鈕，打開時同一塊往左下長大成選單。
//   - 手指按著整塊膠囊往陰影沉下去
//   - 長大時原本的按鈕模糊淡出，選單從右上角放大、由模糊變清楚
//   - 按住或往下滑也會打開，不放手滑到某一項再放開就選它

import SwiftUI
import UIKit

struct MorphCapsule<Closed: View>: View {
    var header: String?
    let items: () -> [PopMenu.Item]
    /// 收起時的內容。拿到的 modifier 掛在打開選單的那顆按鈕上
    @ViewBuilder let closed: (MorphPress) -> Closed

    @Environment(Router.self) private var router
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var open = false
    @State private var expanded = false
    @State private var model = MorphModel()
    @State private var size = CGSize(width: 100, height: Ink.control)
    @State private var content: CGFloat = 0
    @State private var touching = false

    private static var width: CGFloat { 260 }

    var body: some View {
        let height = expanded ? content : size.height
        let corner: CGFloat = expanded ? 30 : size.height / 2
        let shape = RoundedRectangle(cornerRadius: corner, style: .continuous)
        let pressed = touching && !expanded && !reduceMotion
        ZStack(alignment: .topTrailing) {
            menu
                .fixedSize(horizontal: false, vertical: true)
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { content = $0 }
                .opacity(expanded ? 1 : 0)
                .blur(radius: expanded || reduceMotion ? 0 : 10)
                .scaleEffect(expanded || reduceMotion ? 1 : 0.7, anchor: .topTrailing)
                .allowsHitTesting(expanded)
                .accessibilityHidden(!expanded)
            closed(MorphPress(open: $open, model: model))
                .fixedSize()
                .onGeometryChange(for: CGSize.self) { $0.size } action: { size = $0 }
                .opacity(expanded ? 0 : 1)
                .blur(radius: expanded && !reduceMotion ? 8 : 0)
                .allowsHitTesting(!expanded)
                .accessibilityHidden(expanded)
        }
        .frame(width: expanded ? Self.width : size.width, height: height, alignment: .topTrailing)
        .background(Color.cardFill)
        .clipShape(shape)
        .overlay { shape.strokeBorder(Color.inkOutline, lineWidth: Ink.line).allowsHitTesting(false) }
        .offset(x: pressed ? Ink.shift.width : 0, y: pressed ? Ink.shift.height : 0)
        .background { shape.fill(Color.inkShadow).offset(x: Ink.shift.width, y: Ink.shift.height) }
        .contentShape(shape)
        .animation(.snappy(duration: 0.12), value: pressed)
        .gesture(TouchDown { touching = $0 })
        .highPriorityGesture(
            DragGesture(minimumDistance: 12, coordinateSpace: .global)
                .onChanged { model.track($0.location) }
                .onEnded { model.release(at: $0.location, commit: true) },
            including: expanded ? .all : .subviews
        )
        .animation(reduceMotion ? nil : .spring(duration: 0.42, bounce: 0.24), value: expanded)
        .onChange(of: open) { _, now in
            model.open = now
            model.highlight = nil
            router.closeMorph = now ? { open = false } : nil
            guard now else { expanded = false; return }
            Haptic.light()
            guard pressed else { expanded = true; return }
            // 等按下去的那塊彈回原位再長大
            touching = false
            Task {
                try? await Task.sleep(for: .milliseconds(150))
                if open { expanded = true }
            }
        }
        .onDisappear { if open { open = false; router.closeMorph = nil } }
    }

    private var menu: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let header {
                Text(header)
                    .font(.app(.footnote, .semibold))
                    .foregroundStyle(Color.inkSecondary)
                    .padding(.horizontal, 16)
                    .padding(.top, 4)
                    .padding(.bottom, 4)
                    .accessibilityAddTraits(.isHeader)
            }
            // 每次重算的項目 id 都不一樣，用標題認
            ForEach(items(), id: \.title) { item in
                Button { choose(item) } label: { PopMenuRow(item: item) }
                    .buttonStyle(.press)
                    .disabled(!item.enabled)
                    .accessibilityAddTraits(item.on ? .isSelected : [])
                    .background {
                        Capsule().fill(Color.primary.opacity(model.highlight == item.title ? 0.1 : 0)).padding(.horizontal, 8).padding(.vertical, 1)
                    }
                    .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { frame in
                        model.rows[item.title] = (frame, { choose(item) })
                    }
            }
        }
        .padding(.vertical, 8)
        .frame(width: Self.width, alignment: .leading)
    }

    /// 跟捲字一樣：選一個值（沒有圖示）馬上換；做一件事（有圖示）等膠囊收完
    private func choose(_ item: PopMenu.Item) {
        guard open, item.enabled else { return }
        if item.icon == nil {
            item.action()
            open = false
        } else {
            open = false
            Task {
                try? await Task.sleep(for: .milliseconds(300))
                item.action()
            }
        }
    }
}

/// 展開中的選單：手指滑到哪一項
@MainActor @Observable
final class MorphModel {
    var open = false
    var highlight: String?
    @ObservationIgnored var rows: [String: (frame: CGRect, perform: () -> Void)] = [:]

    private func row(at point: CGPoint) -> String? {
        guard open else { return nil }
        return rows.first { $0.value.frame.contains(point) }?.key
    }

    func track(_ point: CGPoint) {
        let id = row(at: point)
        guard id != highlight else { return }
        highlight = id
        if id != nil { Haptic.tick() }
    }

    /// commit 是有滑動過（原地放開只是開選單，不能選到底下那一項）
    func release(at point: CGPoint, commit: Bool) {
        let id = row(at: point)
        highlight = nil
        if commit, let id, let row = rows[id] {
            Haptic.light()
            row.perform()
        }
    }
}

/// 點一下放開就打開；按住或往外滑也會打開，不放手滑到選項上再放開就選它
struct MorphPress: ViewModifier {
    @Binding var open: Bool
    let model: MorphModel
    @State private var hold: Task<Void, Never>?
    @State private var moved = false

    func body(content: Content) -> some View {
        content
            .contentShape(.rect)
            .highPriorityGesture(
                DragGesture(minimumDistance: 0, coordinateSpace: .global)
                    .onChanged { drag in
                        if hold == nil {
                            moved = false
                            hold = Task {
                                try? await Task.sleep(for: .milliseconds(250))
                                if !Task.isCancelled { open = true }
                            }
                        }
                        if hypot(drag.translation.width, drag.translation.height) > 12 { moved = true; open = true }
                        if moved { model.track(drag.location) }
                    }
                    .onEnded { drag in
                        hold?.cancel()
                        hold = nil
                        open = true
                        model.release(at: drag.location, commit: moved)
                    }
            )
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { open = true }
    }
}

/// 手指碰到和離開。SwiftUI 的手勢會被裡面的按鈕搶走，所以用 UIKit 的辨識器並行收
private struct TouchDown: UIGestureRecognizerRepresentable {
    let change: (Bool) -> Void

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        func gestureRecognizer(_ g: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool { true }
    }

    func makeCoordinator(converter: CoordinateSpaceConverter) -> Coordinator { Coordinator() }

    func makeUIGestureRecognizer(context: Context) -> UILongPressGestureRecognizer {
        let g = UILongPressGestureRecognizer()
        g.minimumPressDuration = 0
        g.allowableMovement = .greatestFiniteMagnitude
        g.cancelsTouchesInView = false
        g.delegate = context.coordinator
        return g
    }

    func handleUIGestureRecognizerAction(_ g: UILongPressGestureRecognizer, context: Context) {
        switch g.state {
        case .began, .changed: change(true)
        default: change(false)
        }
    }
}
