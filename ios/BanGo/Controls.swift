// 照捲字（Components.swift）做的幾個控制項，取代系統的樣子：
//   - AppDateRow：一列標題，右邊是墨線框的日期；點了從下面滑出一張短的月曆（或時間轉盤）
//   - appAlert：置中的墨線卡片，主要動作是主色膠囊、取消是外框膠囊，取代 confirmationDialog
//   - NumberStepper：大數字兩邊各一顆 − ＋ 圓鈕（捲字「每日新字」那頁）

import SwiftUI

// MARK: - 日期

struct AppDateRow: View {
    let title: String
    @Binding var date: Date
    var earliest: Date = .distantPast
    var time = false
    @State private var open = false

    private var current: String {
        let style = Date.FormatStyle(date: time ? .omitted : .long, time: time ? .shortened : .omitted,
                                     locale: Locale(identifier: AppSettings.shared.isEnglish ? "en_US" : "zh_TW"),
                                     timeZone: NoticeDates.taipei.timeZone)
        return date.formatted(style)
    }

    var body: some View {
        Button { open = true } label: {
            HStack(spacing: 12) {
                Text(title).foregroundStyle(Color.ink)
                Spacer(minLength: 0)
                Text(current).lineLimit(1).foregroundStyle(Color.ink)
                    .padding(.horizontal, 12).padding(.vertical, 6)
                    .outlinedHardShadow(radius: 16)
            }
            .font(.app(.body))
            .contentShape(.rect)
        }
        .buttonStyle(.pressCard)
        .accessibilityValue(current)
        .sheet(isPresented: $open) {
            VStack(spacing: 8) {
                HStack {
                    Text(title).font(.app(.headline)).foregroundStyle(Color.ink)
                    Spacer()
                    CircleButton(icon: "checkmark", label: L("完成", "Done")) { open = false }
                }
                Group {
                    if time {
                        DatePicker(title, selection: $date, displayedComponents: .hourAndMinute).datePickerStyle(.wheel)
                    } else {
                        DatePicker(title, selection: $date, in: earliest..., displayedComponents: .date).datePickerStyle(.graphical)
                    }
                }
                .labelsHidden()
                .tint(Color.brand)
                .environment(\.timeZone, NoticeDates.taipei.timeZone)
                .frame(maxHeight: .infinity, alignment: .top)
            }
            .padding(.horizontal, Ink.page).padding(.top, 16)
            .background { PaperPage() }
            .presentationDetents([.height(time ? 320 : 480)])
            .calmSheet()
        }
    }
}

// MARK: - 確認視窗

extension View {
    /// 捲字的 appAlert：按鈕照寫的順序排，主要動作在前、取消在後
    func appAlert<A: View>(_ title: String, message: String? = nil, isPresented: Binding<Bool>,
                           @ViewBuilder actions: @escaping () -> A) -> some View {
        modifier(AppAlert(title: title, message: message, isPresented: isPresented, actions: actions))
    }
}

private struct AppAlert<A: View>: ViewModifier {
    let title: String
    let message: String?
    @Binding var isPresented: Bool
    let actions: () -> A
    /// 按下的按鈕要做的事：等確認視窗整個收掉才做，例如接著關掉底下的 sheet，不然 sheet 關不掉
    @State private var pending: (() -> Void)?

    func body(content: Content) -> some View {
        content.fullScreenCover(isPresented: $isPresented, onDismiss: {
            let action = pending
            pending = nil
            action?()
        }) {
            AppAlertScreen(title: title, message: message, actions: actions) { then in
                pending = then
                isPresented = false
            }
            .presentationBackground(.clear)
        }
        .transaction(value: isPresented) { $0.disablesAnimations = true }  // 卡片自己做進退場動畫
    }
}

private struct AppAlertScreen<A: View>: View {
    let title: String
    let message: String?
    let actions: () -> A
    let close: (@escaping () -> Void) -> Void
    @State private var shown = false
    @State private var leaving = false

    private static var button: CGFloat { 48 }
    private static var padding: CGFloat { 14 }

    var body: some View {
        ZStack {
            Color.black.opacity(shown ? 0.3 : 0).ignoresSafeArea()
            VStack(spacing: 16) {
                VStack(alignment: .leading, spacing: 6) {
                    Text(title).font(.app(.headline)).foregroundStyle(Color.ink)
                    if let message { Text(message).font(.app(.subheadline)).foregroundStyle(Color.inkSecondary) }
                }
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 8).padding(.top, 4)
                VStack(spacing: 8) {
                    Group(subviews: actions()) { items in
                        items
                        if items.isEmpty { Button(L("好", "OK")) {} }
                    }
                }
                .buttonStyle(AppAlertButton(close: leave))
            }
            .padding(.top, 8)
            .padding(Self.padding)
            .frame(width: 300)
            .font(.app(.body))
            .outlinedHardShadow(radius: Self.button / 2 + Self.padding, fill: .cardFill)
            .scaleEffect(shown ? 1 : leaving ? 0.92 : 1.18)
            .opacity(shown ? 1 : 0)
            .padding(.vertical, 24)
        }
        .accessibilityAddTraits(.isModal)
        .onAppear { withAnimation(.spring(duration: 0.36, bounce: 0.22)) { shown = true } }
    }

    /// 卡片淡出縮回去之後才關，按鈕的動作等確認視窗收掉才做
    private func leave(_ then: @escaping () -> Void) {
        guard !leaving else { return }
        leaving = true
        withAnimation(.easeIn(duration: 0.18)) { shown = false } completion: {
            var off = Transaction()
            off.disablesAnimations = true
            withTransaction(off) { close(then) }
        }
    }
}

private struct AppAlertButton: PrimitiveButtonStyle {
    let close: (@escaping () -> Void) -> Void

    func makeBody(configuration: Configuration) -> some View {
        let role = configuration.role
        // 跟捲字一樣：一般和確認是主色膠囊，刪除和取消是外框膠囊，刪除用紅字
        let primary = role == nil || role == .confirm
        Button { close { configuration.trigger() } } label: {
            configuration.label
                .multilineTextAlignment(.center)
                .foregroundStyle(role == .destructive ? Color.red : primary ? Color.onBrand : Color.brand)
        }
        .buttonStyle(PillButtonStyle(prominent: primary, height: 48))
    }
}

// MARK: - 數字加減

/// 大數字兩邊各一顆圓鈕；文字由呼叫的地方決定（例如「2 小時」）
struct NumberStepper: View {
    @Binding var value: Int
    let range: ClosedRange<Int>
    var step = 1
    let text: (Int) -> String
    var unit: String?

    var body: some View {
        HStack(spacing: 20) {
            button("minus", L("少一點", "Less"), -step)
            VStack(spacing: 0) {
                Text(text(value)).font(.app(size: 40, .bold)).monospacedDigit().foregroundStyle(Color.ink)
                    .contentTransition(.numericText(value: Double(value)))
                    .lineLimit(1).minimumScaleFactor(0.6)
                if let unit { Text(unit).font(.app(.subheadline)).foregroundStyle(Color.inkSecondary) }
            }
            .frame(minWidth: 120)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(text(value))
            .accessibilityAdjustableAction { direction in
                change(direction == .increment ? step : -step)
            }
            button("plus", L("多一點", "More"), step)
        }
        .frame(maxWidth: .infinity)
    }

    private func button(_ icon: String, _ label: String, _ by: Int) -> some View {
        CircleButton(icon: icon, label: label) { change(by) }
            .disabled(by < 0 ? value <= range.lowerBound : value >= range.upperBound)
            .opacity(by < 0 ? (value <= range.lowerBound ? 0.4 : 1) : (value >= range.upperBound ? 0.4 : 1))
    }

    private func change(_ by: Int) {
        withAnimation(.snappy) { value = min(range.upperBound, max(range.lowerBound, value + by)) }
    }
}
