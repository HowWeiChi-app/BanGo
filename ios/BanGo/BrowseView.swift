// 「探索」分頁：最上面是全部公告，下面是類別、主題、來源三張卡片，點一列就打開那一類的時間軸，右邊的數字是有幾則。
// 右上角的膠囊切換學校。

import SwiftUI

/// 一個時間軸要看哪一種公告
enum NoticeFilter: Hashable {
    case mine             // 我的公告（符合訂閱的）
    case all              // 全部公告
    case tag(String)      // 類別或主題
    case source(String)   // 來源，例如「重要公告」
}

struct BrowseView: View {
    @Environment(NoticeStore.self) private var store
    @State private var scroller = ListScroller()

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: Ink.gap) {
                    SectionBox {
                        BrowseRow(filter: .all, label: L("全部公告", "All Notices")) {
                            Image(systemName: "tray.full").foregroundStyle(Color.brand)
                        }
                    }
                    SectionBox(header: L("類別", "Categories")) {
                        rows(store.categories) { name in
                            BrowseRow(filter: .tag(name), label: TagName.display(name)) {
                                Image(systemName: TagStyle.symbol(name)).foregroundStyle(Color.brand)
                            }
                        }
                    }
                    SectionBox(header: L("主題", "Topics")) {
                        rows(store.topics) { name in
                            BrowseRow(filter: .tag(name), label: "#\(TagName.display(name))") {
                                Image(systemName: TagStyle.symbol(name)).foregroundStyle(Color.brand)
                            }
                        }
                    }
                    if !store.sources.isEmpty {
                        SectionBox(header: L("來源", "Sources")) {
                            rows(store.sources) { source in
                                BrowseRow(filter: .source(source), label: TagName.display(SourceStyle.name(source))) {
                                    Image(systemName: SourceStyle.symbol(source)).foregroundStyle(Color.brand)
                                }
                            }
                        }
                    }
                }
                .pageContent()
                .background(ScrollViewFinder(scroller: scroller))
            }
            .inkPage(scroller, tab: .browse)
            .navigationTitle(L("探索", "Explore"))
        }
        .inkBar { SchoolMenu() }
    }

    private func rows<Row: View>(_ names: [String], @ViewBuilder row: @escaping (String) -> Row) -> some View {
        ForEach(Array(names.enumerated()), id: \.element) { index, name in
            if index > 0 { RowDivider() }
            row(name)
        }
    }
}

/// 一列：圖示、名稱、則數、箭頭
private struct BrowseRow<Icon: View>: View {
    @Environment(NoticeStore.self) private var store
    @Environment(Router.self) private var router
    let filter: NoticeFilter
    let label: String
    @ViewBuilder let icon: Icon

    var body: some View {
        Button {
            router.open(filter)
        } label: {
            HStack(spacing: 14) {
                icon.font(.app(.body)).frame(width: 24)
                Text(label).font(.app(.body)).foregroundStyle(Color.ink)
                Spacer(minLength: 8)
                Text("\(store.notices(filter).count)")
                    .font(.app(.body))
                    .monospacedDigit()
                    .foregroundStyle(Color.inkSecondary)
                Image(systemName: "chevron.right")
                    .font(.app(.footnote, .semibold))
                    .foregroundStyle(Color.inkTertiary)
                    .accessibilityHidden(true)
            }
            .sectionRow()
            .contentShape(.rect)
        }
        .buttonStyle(.press)
        .accessibilityElement(children: .combine)
    }
}

/// 右上角的膠囊：寫著現在看的學校，點了跳出學校清單
private struct SchoolMenu: View {
    @Bindable private var settings = AppSettings.shared

    var body: some View {
        MorphCapsule(header: L("切換學校", "Switch School"), items: {
            School.choices.map { school in
                PopMenu.Item(title: school.displayName, on: school.id == settings.school.id) { settings.schoolID = school.id }
            }
        }) { press in
            // 捲字探索頁的「為您精選」：黑色粗體，旁邊灰色的上下箭頭
            HStack(spacing: 4) {
                Text(settings.school.displayName).font(.app(.subheadline, .bold)).foregroundStyle(Color.ink)
                Image(systemName: "chevron.up.chevron.down").font(.app(.caption2, .bold)).foregroundStyle(Color.inkSecondary)
            }
            .padding(.horizontal, 16)
            .frame(minWidth: Ink.control, minHeight: Ink.control)
            .modifier(press)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(L("切換學校", "Switch School"))
            .accessibilityValue(settings.school.displayName)
        }
    }
}
