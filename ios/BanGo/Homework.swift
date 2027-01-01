// 作業本：自己記老師交代的作業，跟公告的待辦一起排在代理人的「接下來要做的事」。
// 只存在這支 iPhone 上（homework.json），不用登入、不上傳，跟選哪間學校無關。
// 也可以拍黑板：在手機上辨識文字（Vision），用找公告日期的同一套規則（NoticeDates）抓出日期，加入前一定先給使用者看、可以改。

import Foundation
import Observation
import PhotosUI
import SwiftUI
import Vision

nonisolated struct Homework: Codable, Identifiable, Hashable, Sendable {
    var id = UUID()
    var title: String
    var subject = ""
    /// 哪一天要交，台灣時間的 "yyyy-MM-dd"
    var due: String
    var done = false
    var doneAt: Date?
    /// 不是自己打的：例如捷徑從 Classroom 通知記下來的，日期可能是猜的，畫面上會提醒去確認
    var note: String?

    /// 那一天 0 點（台灣時間）
    var dueDate: Date { HomeworkDay.date(due) ?? .now }

    /// 加入行事曆用：沒有時間，算截止日
    var asTask: AgentTask {
        AgentTask(noticeID: "homework:\(id.uuidString)", title: title, date: dueDate, hasTime: false, isDeadline: true,
                  quote: "", source: subject.isEmpty ? nil : subject)
    }
}

/// 作業的日期都用台灣時間的「哪一天」
nonisolated enum HomeworkDay {
    static func key(_ date: Date) -> String {
        let parts = NoticeDates.taipei.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", parts.year!, parts.month!, parts.day!)
    }

    static func date(_ key: String) -> Date? {
        let numbers = key.split(separator: "-").compactMap { Int($0) }
        guard numbers.count == 3 else { return nil }
        return NoticeDates.taipei.date(from: DateComponents(year: numbers[0], month: numbers[1], day: numbers[2]))
    }

    /// 今天之後第幾天（今天 0、明天 1、昨天 -1）
    static func offset(_ key: String, now: Date = .now) -> Int {
        guard let day = date(key) else { return 0 }
        let calendar = NoticeDates.taipei
        return calendar.dateComponents([.day], from: calendar.startOfDay(for: now), to: day).day ?? 0
    }

    static func adding(_ days: Int, to now: Date = .now) -> String {
        key(NoticeDates.taipei.date(byAdding: .day, value: days, to: now) ?? now)
    }
}

@Observable
final class HomeworkStore {
    /// App 和捷徑動作（HomeworkIntents.swift）用同一份，捷徑在背景記的作業打開 App 就看得到
    static let shared = HomeworkStore()

    private(set) var items: [Homework] = []
    private static let fileURL = URL.applicationSupportDirectory.appending(path: "homework.json")

    init() { load() }

    /// 重新讀檔：捷徑可能在 App 沒開的時候寫進去
    func load() {
        guard let data = try? Data(contentsOf: Self.fileURL) else { return }
        if let saved = try? JSONDecoder().decode([Homework].self, from: data) {
            // 完成超過 30 天的不用留
            let old = Date.now.addingTimeInterval(-30 * 86400)
            items = saved.filter { !($0.done && ($0.doneAt ?? .distantPast) < old) }
        } else {
            // 讀不懂（例如格式改過）：先另存一份，不要直接蓋掉使用者打的東西
            try? FileManager.default.moveItem(at: Self.fileURL, to: Self.fileURL.deletingPathExtension().appendingPathExtension("broken.json"))
        }
    }

    /// 還沒做完的，快到期的在前面（過期的也留著，直到按完成）
    var open: [Homework] { items.filter { !$0.done }.sorted { ($0.due, $0.title) < ($1.due, $1.title) } }

    /// 最近 7 天按完成的，可以復原
    var recentlyDone: [Homework] {
        let since = Date.now.addingTimeInterval(-7 * 86400)
        return items.filter { $0.done && ($0.doneAt ?? .distantPast) > since }.sorted { ($0.doneAt ?? .now) > ($1.doneAt ?? .now) }
    }

    func save(_ homework: Homework) {
        var homework = homework
        homework.title = homework.title.trimmingCharacters(in: .whitespacesAndNewlines)
        homework.subject = homework.subject.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !homework.title.isEmpty else { return }
        if let index = items.firstIndex(where: { $0.id == homework.id }) { items[index] = homework } else { items.append(homework) }
        persist()
    }

    /// 從通知記的：同一份作業（標題一樣、還沒完成）已經有了就不再加，回傳有沒有加
    @discardableResult
    func addIfNew(_ homework: Homework) -> Bool {
        load()
        let title = homework.title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !items.contains(where: { !$0.done && $0.title == title && $0.subject == homework.subject }) else { return false }
        save(homework)
        return true
    }

    func delete(_ homework: Homework) {
        items.removeAll { $0.id == homework.id }
        persist()
    }

    func setDone(_ homework: Homework, _ done: Bool) {
        guard let index = items.firstIndex(where: { $0.id == homework.id }), items[index].done != done else { return }
        // 「我的」的紀錄：完成記在今天，取消完成減在當初完成的那天
        if done { ActivityLog.shared.add(HomeworkDay.key(.now), 1) }
        else if let at = items[index].doneAt { ActivityLog.shared.add(HomeworkDay.key(at), -1) }
        items[index].done = done
        items[index].doneAt = done ? .now : nil
        persist()
    }

    /// 設定裡的「清除作業、課表和讀書計畫」
    func deleteAll() {
        items = []
        persist()
    }

    private func persist() {
        try? FileManager.default.createDirectory(at: .applicationSupportDirectory, withIntermediateDirectories: true)
        try? JSONEncoder().encode(items).write(to: Self.fileURL, options: .atomic)
        WidgetBridge.updateHomework(open)
    }
}

// MARK: - 拍黑板

nonisolated enum BoardReader {
    struct Draft: Identifiable, Sendable {
        let id = UUID()
        var title: String
        var subject: String
        var due: String
        var include: Bool
        /// 那一行沒寫日期，先放明天
        var guessed = false
    }

    /// 照片裡的文字，一行一個，由上到下
    static func lines(in image: CGImage, orientation: CGImagePropertyOrientation) async -> [String] {
        await Task.detached(priority: .userInitiated) {
            let request = VNRecognizeTextRequest()
            request.recognitionLevel = .accurate
            request.recognitionLanguages = ["zh-Hant", "en-US"]
            request.usesLanguageCorrection = true
            try? VNImageRequestHandler(cgImage: image, orientation: orientation).perform([request])
            return (request.results ?? [])
                .sorted { $0.boundingBox.midY > $1.boundingBox.midY }
                .compactMap { $0.topCandidates(1).first?.string.trimmingCharacters(in: .whitespaces) }
                .filter { !$0.isEmpty }
        }.value
    }

    private static let subjects = ["國文", "英文", "數學", "物理", "化學", "生物", "地科", "地球科學", "歷史", "地理", "公民",
                                   "自然", "社會", "音樂", "美術", "體育", "資訊", "生活科技", "健康", "家政", "英聽"]
    private static let dateToken = try! NSRegularExpression(pattern:
        #"(?:\d{2,4}\s*[年/.\-]\s*)?\d{1,2}\s*[月/.\-]\s*\d{1,2}\s*日?\s*(?:[(（]\s*(?:星期|週|周)?[一二三四五六日天]\s*[)）])?(?:\s*(?:前|止|截止|繳交|交))*"#)

    /// 一段文字裡提到的第一個科目（課程名稱常常是「高二數學」這種）
    static func subject(in text: String) -> String? { subjects.first { text.contains($0) } }

    /// 每一行變成一份草稿：
    ///   - 寫了以後日期的：那天交，預設勾起來
    ///   - 沒寫日期的：先放明天，預設不勾，標示是猜的（黑板上常常只寫作業，不寫哪天交）
    ///   - 只有日期、而且是今天或以前的（黑板角落的「今天日期」）：不要
    static func drafts(from lines: [String], now: Date = .now) -> [Draft] {
        lines.compactMap { line in
            // 一行裡有好幾個像日期的（「習作 2-1」也長得像 2/1）：寫了「交、前、止」的優先，不然用最後一個
            let mentions = NoticeDates.find(title: "", content: line, posted: now)
            let mention = mentions.first(where: { $0.kind == .deadline }) ?? mentions.last
            var text = line
            if let mention {
                let wanted = NoticeDates.taipei.dateComponents([.month, .day], from: mention.date)
                // 只拿掉那個日期本身，「2-1」這種留著
                let matches = dateToken.matches(in: line, range: NSRange(line.startIndex..., in: line))
                if let match = matches.last(where: { match in
                    guard let range = Range(match.range, in: line) else { return false }
                    let numbers = line[range].split(whereSeparator: { !$0.isNumber }).compactMap { Int($0) }
                    return numbers.count >= 2 && numbers.suffix(2).elementsEqual([wanted.month!, wanted.day!])
                }), let range = Range(match.range, in: line) {
                    text.replaceSubrange(range, with: " ")
                }
            }
            text = text.trimmingCharacters(in: .whitespaces)
            // 前面的編號「1.」「一、」「-」；「2.1 習作」的 2.1 不是編號
            text = text.replacingOccurrences(of: #"^(?:\d{1,2}\s*[.、)）](?!\d)|[一二三四五六七八九十]+\s*[、.]|[-•·*])\s*"#, with: "", options: .regularExpression)
            var subject = ""
            if let found = subjects.first(where: { text.hasPrefix($0) || text.contains("[\($0)]") || text.contains("【\($0)】") }) {
                subject = found
                if text.hasPrefix(found) { text.removeFirst(found.count) }
            }
            let title = text.trimmingCharacters(in: CharacterSet(charactersIn: " ：:、,，.。—–•·*()（）[]【】").union(.whitespaces))
                .replacingOccurrences(of: #"\s{2,}"#, with: " ", options: .regularExpression)
            guard let mention else {
                guard title.count >= 2 else { return nil }  // 辨識出來的雜訊
                return Draft(title: title, subject: subject, due: HomeworkDay.adding(1, to: now), include: false, guessed: true)
            }
            let due = HomeworkDay.key(mention.date)
            let future = HomeworkDay.offset(due, now: now) > 0
            if title.isEmpty, subject.isEmpty, !future { return nil }  // 黑板角落的今天日期
            return Draft(title: title.isEmpty ? line : title, subject: subject, due: due, include: future)
        }
    }
}

// MARK: - 代理人頁上的「加作業」「拍照加作業」

/// 跟 JuanGo 的「建立新清單」「建立新資料夾」同一種卡片
struct HomeworkEntryCard: View {
    @Environment(HomeworkStore.self) private var homework
    @State private var editing: HomeworkEditing?
    @State private var camera = false
    @State private var photo: PhotosPickerItem?
    @State private var reading = false
    @State private var drafts: DraftList?

    private static let hasCamera = UIImagePickerController.isSourceTypeAvailable(.camera)

    var body: some View {
        SectionBox {
            row(L("加作業", "Add Homework"), "plus.circle.fill") {
                editing = HomeworkEditing(Homework(title: "", due: HomeworkDay.adding(1)), isNew: true)
            }
            RowDivider()
            if Self.hasCamera {
                row(L("拍黑板加作業", "Scan the Board"), "camera.fill") { camera = true }
            } else {
                PhotosPicker(selection: $photo, matching: .images) { label(L("從照片加作業", "Add from Photo"), "photo.fill") }
                    .buttonStyle(.press)
            }
        }
        .sheet(item: $editing) { HomeworkEditor(editing: $0) }
        .sheet(item: $drafts) { DraftsSheet(list: $0) }
        .fullScreenCover(isPresented: $camera) { CameraPicker { image in if let image { read(image) } }.ignoresSafeArea() }
        .onChange(of: photo) { _, item in
            guard let item else { return }
            photo = nil
            Task {
                if let data = try? await item.loadTransferable(type: Data.self), let image = UIImage(data: data) { read(image) }
            }
        }
    }

    private func read(_ image: UIImage) {
        guard let cg = image.cgImage else { return }
        reading = true
        Task {
            let lines = await BoardReader.lines(in: cg, orientation: Self.orientation(image.imageOrientation))
            reading = false
            let found = BoardReader.drafts(from: lines)
            if found.isEmpty {
                // 沒讀到字：直接打開「加作業」讓使用者自己打
                editing = HomeworkEditing(Homework(title: "", due: HomeworkDay.adding(1)), isNew: true)
            } else {
                drafts = DraftList(drafts: found)
            }
        }
    }

    /// 手機拍的照片常常是轉過的，要告訴 Vision 怎麼擺才讀得到字
    static func orientation(_ value: UIImage.Orientation) -> CGImagePropertyOrientation {
        switch value {
        case .up: .up
        case .down: .down
        case .left: .left
        case .right: .right
        case .upMirrored: .upMirrored
        case .downMirrored: .downMirrored
        case .leftMirrored: .leftMirrored
        case .rightMirrored: .rightMirrored
        @unknown default: .up
        }
    }

    private func row(_ title: String, _ icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) { label(title, icon) }.buttonStyle(.press)
    }

    private func label(_ title: String, _ icon: String) -> some View {
        HStack(spacing: 14) {
            Image(systemName: icon).font(.app(.body)).foregroundStyle(Color.brand).frame(width: 24)
            Text(title).font(.app(.headline)).foregroundStyle(Color.brand)
            Spacer(minLength: 0)
            if reading, icon != "plus.circle.fill" { ProgressView() }
        }
        .sectionRow()
        .contentShape(.rect)
    }
}

struct HomeworkEditing: Identifiable {
    let id = UUID()
    var homework: Homework
    var isNew: Bool
    init(_ homework: Homework, isNew: Bool) { self.homework = homework; self.isNew = isNew }
}

struct DraftList: Identifiable {
    let id = UUID()
    var drafts: [BoardReader.Draft]
}

// MARK: - 一份作業（接下來要做的事裡）

struct HomeworkRow: View {
    @Environment(HomeworkStore.self) private var homework
    @Environment(AgentStore.self) private var agent
    let item: Homework
    let onEdit: () -> Void
    let onAdd: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Button(action: onEdit) { TaskSummary(task: item.asTask) }
                .buttonStyle(.press)
                .accessibilityHint(L("編輯作業", "Edit"))
            Text((item.subject.isEmpty ? L("作業", "Homework") : L("作業 · \(item.subject)", "Homework · \(item.subject)")) + (item.note.map { " · \($0)" } ?? ""))
                .font(.app(.footnote))
                .foregroundStyle(Color.inkSecondary)
                .lineLimit(1)
            HStack(spacing: 10) {
                Button { Haptic.success(); homework.setDone(item, true) } label: { Label(L("完成", "Done"), systemImage: "checkmark") }
                    .buttonStyle(PillButtonStyle(prominent: true, compact: true))
                if agent.handled(item.asTask) == .added {
                    Label(L("已在行事曆", "In Calendar"), systemImage: "calendar")
                        .font(.app(.subheadline, .semibold)).foregroundStyle(Color.brand)
                } else if HomeworkDay.offset(item.due) >= 0 {
                    Button(action: onAdd) { Label(L("加入行事曆", "Add"), systemImage: "calendar.badge.plus") }
                        .buttonStyle(PillButtonStyle(compact: true))
                }
                Spacer(minLength: 0)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// 最近完成的作業：劃掉，可以復原
struct DoneHomeworkSection: View {
    @Environment(HomeworkStore.self) private var homework

    var body: some View {
        let done = homework.recentlyDone
        if !done.isEmpty {
            SectionBox(header: L("已完成", "Done")) {
                ForEach(Array(done.enumerated()), id: \.element.id) { index, item in
                    if index > 0 { Divider() }
                    HStack(spacing: 12) {
                        Image(systemName: "checkmark.circle.fill").foregroundStyle(Color.brand).accessibilityHidden(true)
                        Text(item.title).strikethrough().foregroundStyle(Color.inkSecondary).lineLimit(1)
                        Spacer(minLength: 0)
                        Button(L("復原", "Undo")) { Haptic.tick(); homework.setDone(item, false) }
                            .font(.app(.subheadline, .semibold))
                            .foregroundStyle(Color.brand)
                            .buttonStyle(.press)
                    }
                    .font(.app(.body))
                    .sectionRow()
                }
            }
        }
    }
}

// MARK: - 編輯一份作業

struct HomeworkEditor: View {
    @Environment(HomeworkStore.self) private var homework
    @Environment(TimetableStore.self) private var timetable
    @Environment(SchoolCalendarStore.self) private var calendar
    /// 使用者自己點過日期就不再跟著科目改
    @State private var pickedDay = false
    @Environment(\.dismiss) private var dismiss
    @State private var item: Homework
    let isNew: Bool
    @FocusState private var typing: Bool

    init(editing: HomeworkEditing) {
        _item = State(initialValue: editing.homework)
        isNew = editing.isNew
    }

    private var canSave: Bool { !item.title.trimmingCharacters(in: .whitespaces).isEmpty }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Ink.gap) {
                HStack {
                    CircleButton(icon: "xmark", label: L("取消", "Cancel")) { dismiss() }
                    Spacer()
                    if canSave {
                        CircleButton(icon: "checkmark", label: L("儲存", "Save")) {
                            item.note = nil  // 自己看過、存過，就不用再提醒確認
                            homework.save(item)
                            dismiss()
                        }
                    }
                }
                Text(isNew ? L("加作業", "Add Homework") : L("編輯作業", "Edit Homework"))
                    .font(.app(.largeTitle, .bold)).foregroundStyle(Color.ink)
                SectionBox {
                    TextField(L("要做什麼，例如：習作 2-1", "What to do, e.g. Workbook 2-1"), text: $item.title, axis: .vertical)
                        .focused($typing)
                        .sectionRow()
                    Divider()
                    TextField(L("科目（可以不填）", "Subject (optional)"), text: $item.subject).sectionRow()
                }
                .font(.app(.body))
                SectionBox(header: L("哪一天要交", "Due"), verticalPadding: 12) {
                    DayStrip(selection: Binding(get: { item.due }, set: { item.due = $0; pickedDay = true }))
                }
                if !isNew {
                    SectionBox {
                        Button(role: .destructive) {
                            homework.delete(item)
                            dismiss()
                        } label: {
                            HStack(spacing: 14) {
                                Image(systemName: "trash").frame(width: 24)
                                Text(L("刪除這份作業", "Delete"))
                                Spacer(minLength: 0)
                            }
                            .foregroundStyle(Color.urgent)
                            .contentShape(.rect)
                        }
                        .font(.app(.body))
                        .sectionRow()
                        .buttonStyle(.press)
                    }
                }
            }
            .padding(.horizontal, Ink.page).padding(.top, 16).padding(.bottom, 28)
        }
        .scrollDismissesKeyboard(.interactively)
        .background { PaperPage() }
        .presentationDragIndicator(.visible)
        .task { if isNew, item.title.isEmpty { typing = true } }
        // 新作業填了科目：課表上有這一科，就預設交下一堂課那天
        .onChange(of: item.subject) { _, subject in
            if isNew, !pickedDay, let day = timetable.table.nextDay(of: subject, off: calendar.offDays) { item.due = day }
        }
    }
}

/// 選哪一天：一排日期格子，左右滑。從今天（或原本的日期，如果更早）到 60 天後
struct DayStrip: View {
    @Binding var selection: String

    var body: some View {
        let start = min(0, HomeworkDay.offset(selection))
        ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(start...60, id: \.self) { offset in
                        let key = HomeworkDay.adding(offset)
                        let on = key == selection
                        Button { selection = key } label: {
                            VStack(spacing: 2) {
                                Text(name(offset, key)).font(.app(.caption, .bold))
                                Text(monthDay(key)).font(.app(.headline, .bold)).monospacedDigit()
                            }
                            .foregroundStyle(on ? Color.onBrand : Color.ink)
                            .frame(width: 58, height: 56)
                            .outlinedHardShadow(radius: 14, fill: on ? .brand : .paper)
                        }
                        .buttonStyle(.press)
                        .accessibilityAddTraits(on ? .isSelected : [])
                        .id(key)
                    }
                }
                .padding(.vertical, 2)
            }
            .onAppear { proxy.scrollTo(selection, anchor: .center) }
        }
    }

    private func name(_ offset: Int, _ key: String) -> String {
        switch offset {
        case 0: L("今天", "Today")
        case 1: L("明天", "Tmrw")
        case 2: L("後天", "In 2d")
        default:
            HomeworkDay.date(key).map { date in
                let weekday = NoticeDates.taipei.component(.weekday, from: date)
                return L("週" + ["日", "一", "二", "三", "四", "五", "六"][weekday - 1], NoticeDates.taipei.shortWeekdaySymbols[weekday - 1])
            } ?? ""
        }
    }

    private func monthDay(_ key: String) -> String {
        guard let date = HomeworkDay.date(key) else { return "" }
        let parts = NoticeDates.taipei.dateComponents([.month, .day], from: date)
        return "\(parts.month!)/\(parts.day!)"
    }
}

// MARK: - 拍照後的確認

struct DraftsSheet: View {
    @Environment(HomeworkStore.self) private var homework
    @Environment(\.dismiss) private var dismiss
    @State private var drafts: [BoardReader.Draft]

    init(list: DraftList) { _drafts = State(initialValue: list.drafts) }

    private var picked: [BoardReader.Draft] { drafts.filter { $0.include && !$0.title.trimmingCharacters(in: .whitespaces).isEmpty } }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Ink.gap) {
                HStack {
                    CircleButton(icon: "xmark", label: L("取消", "Cancel")) { dismiss() }
                    Spacer()
                    if !picked.isEmpty {
                        CircleButton(icon: "checkmark", label: L("加入 \(picked.count) 份作業", "Add \(picked.count)")) {
                            for draft in picked { homework.save(Homework(title: draft.title, subject: draft.subject, due: draft.due)) }
                            dismiss()
                        }
                    }
                }
                Text(L("黑板上找到這些", "Found on the Board")).font(.app(.largeTitle, .bold)).foregroundStyle(Color.ink)
                SectionBox(footer: L("只會加入打勾的。日期和科目加入後點作業就能改；沒找到的，按「加作業」自己打。",
                                     "Only checked items are added. Tap an item later to change its date or subject.")) {
                    ForEach($drafts) { $draft in
                        if draft.id != drafts.first?.id { Divider() }
                        HStack(alignment: .top, spacing: 12) {
                            Button { draft.include.toggle() } label: {
                                Image(systemName: draft.include ? "checkmark.circle.fill" : "circle")
                                    .font(.app(.title3))
                                    .foregroundStyle(draft.include ? Color.brand : Color.inkTertiary)
                            }
                            .buttonStyle(.press)
                            .accessibilityLabel(draft.include ? L("不加入", "Skip") : L("加入", "Include"))
                            .tickFeedback(draft.include)
                            VStack(alignment: .leading, spacing: 4) {
                                TextField(L("作業", "Homework"), text: $draft.title, axis: .vertical).font(.app(.body))
                                Text(detail(draft)).font(.app(.footnote, .semibold)).foregroundStyle(Color.inkSecondary)
                            }
                        }
                        .sectionRow()
                    }
                }
            }
            .padding(.horizontal, Ink.page).padding(.top, 16).padding(.bottom, 28)
        }
        .scrollDismissesKeyboard(.interactively)
        .background { PaperPage() }
        .presentationDragIndicator(.visible)
    }

    private func detail(_ draft: BoardReader.Draft) -> String {
        let parts = HomeworkDay.date(draft.due).map { NoticeDates.taipei.dateComponents([.month, .day], from: $0) }
        let day = draft.guessed ? L("沒寫日期，先放明天", "No date, set to tomorrow")
            : parts.map { L("\($0.month!)月\($0.day!)日交", "Due \($0.month!)/\($0.day!)") } ?? ""
        return [day, draft.subject].filter { !$0.isEmpty }.joined(separator: " · ")
    }
}

/// 系統的相機畫面
struct CameraPicker: UIViewControllerRepresentable {
    let done: (UIImage?) -> Void
    @Environment(\.dismiss) private var dismiss

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let picker = UIImagePickerController()
        picker.sourceType = .camera
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ controller: UIImagePickerController, context: Context) {}
    func makeCoordinator() -> Coordinator { Coordinator(self) }

    final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        let parent: CameraPicker
        init(_ parent: CameraPicker) { self.parent = parent }

        func imagePickerController(_ picker: UIImagePickerController, didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            let image = info[.originalImage] as? UIImage
            parent.dismiss()
            parent.done(image)
        }

        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) {
            parent.dismiss()
            parent.done(nil)
        }
    }
}
