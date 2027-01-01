// 顏色和小圖示。外觀跟 JuanGo 同一套：主題色相的頁底加紙質底紋、深一階的卡片、墨線外框和硬邊陰影（Ink.swift）。

import SwiftUI

extension Color {
    // 跟著設定裡的「顏色」變的那些（AppSettings.swift 的 Palette）：
    /// 頁底
    @MainActor static var paper: Color { Palette.current.paper }
    /// 卡片、按鈕、搜尋框的底色：比頁底深一階。一定不透明，硬陰影才不會從底下透出來
    @MainActor static var cardFill: Color { Palette.current.cardFill }
    /// 卡片裡再深一階的底，例如還沒載入的圖片
    @MainActor static var paperChip: Color { Palette.current.paperChip }
    /// 換頁時移動中那頁外圈 1pt 的邊：深色是亮邊，淺色是暗邊
    @MainActor static var pageRim: Color { Palette.current.pageRim }
    /// App 的主色。所有按鈕、連結都用它
    @MainActor static var brand: Color { Palette.current.brand }

    /// 主色底上面的字：淺色是白，深色的主色調亮了，所以用接近黑的
    static let onBrand = dynamic(light: .white, dark: UIColor(white: 0.08, alpha: 1))

    // 墨線（JuanGo 的 inkOutline、inkShadow）：淺色是深墨黑，深色改成柔和的微亮外框＋黑陰影
    static let inkOutline = dynamic(light: UIColor(white: 0, alpha: 0.82), dark: UIColor(white: 1, alpha: 0.24))
    static let inkShadow = dynamic(light: UIColor(white: 0, alpha: 0.82), dark: UIColor(white: 0, alpha: 0.72))

    // 文字的三種深淺（JuanGo 的 primary、textSecondary、textTertiary）：
    static let ink = Color.primary
    static let inkSecondary = dynamic(light: UIColor(red: 0x56 / 255, green: 0x56 / 255, blue: 0x5B / 255, alpha: 1), dark: .secondaryLabel)
    static let inkTertiary = dynamic(light: UIColor(red: 0x72 / 255, green: 0x72 / 255, blue: 0x7A / 255, alpha: 1),
                                     dark: UIColor(red: 235 / 255, green: 235 / 255, blue: 245 / 255, alpha: 0.46))

    /// 緊急公告（停課、颱風）的字
    static let urgent = dynamic(light: UIColor(red: 0.66, green: 0.10, blue: 0.16, alpha: 1),
                                dark: UIColor(red: 0.99, green: 0.62, blue: 0.60, alpha: 1))

    private static func dynamic(light: UIColor, dark: UIColor) -> Color {
        Color(UIColor { $0.userInterfaceStyle == .dark ? dark.resolvedColor(with: $0) : light })
    }
}

/// 公告來源的資訊：名稱、圖示、顏色
enum SourceStyle {
    static func symbol(_ source: String) -> String {
        switch source {
        case "重要公告": "megaphone.fill"
        case "學生": "person.2.fill"
        case "來文公告": "envelope.fill"
        case "行事曆": "calendar"
        // 其他學校的分類
        case "最新消息": "newspaper.fill"
        case "學生園地", "學生專區": "person.2.fill"
        case "來文宣導": "envelope.fill"
        case "行政公告": "building.columns.fill"
        case "活動競賽": "trophy.fill"
        case "升學訊息": "graduationcap.fill"
        case "獎助學金": "dollarsign.circle.fill"
        default: "doc.text.fill"
        }
    }

    /// 每個來源固定一個顏色（橘紅、藍、綠、紫、金），深淺鮮豔程度跟著設定裡的顏色主題（Palette.sources）
    @MainActor static func color(_ source: String) -> Color {
        let index: Int? = switch source {
        case "重要公告", "最新消息", "行政公告": 0
        case "學生", "學生園地", "學生專區": 1
        case "來文公告", "來文宣導": 2
        case "行事曆", "升學訊息": 3
        case "活動競賽", "獎助學金": 4
        default: nil
        }
        guard let index else { return .inkTertiary }
        return Palette.current.sources[index]
    }

    static func name(_ source: String) -> String { source.isEmpty ? "校網" : source }
}

/// 圓形的來源頭像，像 RSS 閱讀器裡每個網站的小 icon
struct SourceAvatar: View {
    let source: String
    var size: CGFloat = 40

    var body: some View {
        Image(systemName: SourceStyle.symbol(source))
            .font(.system(size: size * 0.42, weight: .semibold))
            .foregroundStyle(SourceStyle.color(source))
            .frame(width: size, height: size)
            // 頁底色加一圈墨線，跟卡片同一套顏色
            .background(Palette.current.paper, in: .circle)
            .overlay(Circle().strokeBorder(Color.inkOutline, lineWidth: 1))
            .accessibilityHidden(true)
    }
}

/// 類別、主題的圖示（「分類」和設定用）
enum TagStyle {
    static func symbol(_ name: String) -> String {
        switch name {
        case "教務": "book"
        case "學務": "figure.walk"
        case "輔導": "heart.text.square"
        case "獎學金": "dollarsign.circle"
        case "比賽": "trophy"
        case "考試": "pencil.and.list.clipboard"
        case "停課": "exclamationmark.triangle"
        default: "number"
        }
    }
}

/// 輕量的紙質底紋：開 App 時做一張 128×128 的無縫噪點圖，平鋪在頁底上面（跟 JuanGo 同一組種子）
struct PaperGrain: View {
    @Environment(\.colorScheme) private var scheme

    private static let tile: UIImage = {
        let size = 128
        var pixels = [UInt8](repeating: 255, count: size * size * 4)
        var state: UInt64 = 0x5DEECE66D
        for i in 0..<(size * size) {
            state = state &* 6364136223846793005 &+ 1442695040888963407
            let v = UInt8((state >> 56) & 0xFF)
            pixels[i * 4] = v
            pixels[i * 4 + 1] = v
            pixels[i * 4 + 2] = v
        }
        guard let provider = CGDataProvider(data: Data(pixels) as CFData),
              let image = CGImage(width: size, height: size, bitsPerComponent: 8, bitsPerPixel: 32,
                                  bytesPerRow: size * 4, space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                                  provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent)
        else { return UIImage() }
        return UIImage(cgImage: image)
    }()

    var body: some View {
        Image(uiImage: Self.tile)
            .resizable(resizingMode: .tile)
            .blendMode(scheme == .dark ? .softLight : .multiply)
            .opacity(scheme == .dark ? 0.14 : 0.09)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

/// 一整頁的底：頁底顏色＋紙質底紋。不透明，換頁時才蓋得住下面那頁
struct PaperPage: View {
    var body: some View {
        ZStack {
            Color.paper
            PaperGrain()
        }
        .compositingGroup()  // 底紋只跟這一頁的底色混色，不要混到後面的頁面
        .ignoresSafeArea()
    }
}

extension View {
    /// 頁底，連上下的安全區域（瀏海、底部橫條那邊）一起蓋滿。
    /// containerBackground(for: .navigation) 是系統導覽容器自己的底色，沒設的話換頁時邊緣會露出系統的白色
    func paperBackground() -> some View {
        self
            .scrollContentBackground(.hidden)
            .background { PaperPage() }
            .containerBackground(Color.paper, for: .navigation)
    }
}
