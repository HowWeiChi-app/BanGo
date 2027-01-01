// 比賽展示版的內容，只有編譯時加了 CONTEST 才會進 App（tools/build_contest.sh）。
// 學校、活動都是虛構的；日期照今天往後推，哪天展示都有快到期的事。

#if CONTEST
import Foundation

enum Showcase {
    static let school = School(id: "demo", name: "示範高中", englishName: "Demo High", dataPath: "")

    static let data: NoticeData = {
        var data = NoticeData()
        data.categories = NoticeStore.fallbackCategories
        data.topics = NoticeStore.fallbackTopics
        data.notices = items.enumerated().map { index, item in
            let posted = Date.now.addingTimeInterval(-Double(item.hoursAgo) * 3600)
            let raw: [String: Any] = [
                "title": item.title, "date": stamp(posted), "url": "https://demo.invalid/\(index)",
                "source": item.source, "categories": item.categories, "topics": item.topics,
                "for_students": true, "content": item.content,
            ]
            return try! JSONDecoder().decode(Notice.self, from: JSONSerialization.data(withJSONObject: raw))
        }
        return data
    }()

    private struct Item {
        let hoursAgo: Int, source: String, categories: [String], topics: [String], title: String, content: String
    }

    /// 幾天後的日期，寫成校網常見的民國年，例如「116年1月5日（星期二）」。遇到週末往後順延到上課日，after 再往後幾個上課日
    private static func day(_ offset: Int, after extra: Int = 0) -> String {
        func schoolDay(_ date: Date) -> Date {
            var date = date
            while NoticeDates.taipei.isDateInWeekend(date) { date += 86400 }
            return date
        }
        var date = schoolDay(Date.now.addingTimeInterval(Double(offset) * 86400))
        for _ in 0..<extra { date = schoolDay(date + 86400) }
        let parts = NoticeDates.taipei.dateComponents([.year, .month, .day, .weekday], from: date)
        return "\(parts.year! - 1911)年\(parts.month!)月\(parts.day!)日（星期\(["日", "一", "二", "三", "四", "五", "六"][parts.weekday! - 1])）"
    }

    private static func stamp(_ date: Date) -> String {
        let p = NoticeDates.taipei.dateComponents([.year, .month, .day, .hour, .minute], from: date)
        return String(format: "%04d-%02d-%02d %02d:%02d", p.year!, p.month!, p.day!, p.hour!, p.minute!)
    }

    private static let items: [Item] = [
        Item(hoursAgo: 1, source: "重要公告", categories: ["教務"], topics: ["考試"], title: "第三次段考考試範圍與時程",
             content: "一、考試日期：自\(day(12))起至\(day(12, after: 1))止。\n二、各科考試範圍請見各班公布欄，國文、英文加考課外閱讀。\n三、考試當天請攜帶學生證，遲到 15 分鐘以上不得入場。"),
        Item(hoursAgo: 3, source: "學生", categories: ["獎學金"], topics: [], title: "晨光獎助學金開始申請",
             content: "一、申請資格：上學期學業成績平均 80 分以上，且無小過以上紀錄。\n二、獎助金額：每名 5,000 元，共 20 名。\n三、請於\(day(3))下午5時前將申請表、成績單影本及 300 字自傳繳交至輔導室。"),
        Item(hoursAgo: 6, source: "學生", categories: ["學務"], topics: [], title: "寒假科學探索營報名",
             content: "一、活動時間：\(day(30))上午9時至下午4時，地點在自然大樓三樓。\n二、報名時間：即日起至\(day(6))止，額滿為止。\n三、費用 300 元，含午餐與材料。\n四、請填寫線上表單報名，錄取名單另行公告。"),
        Item(hoursAgo: 22, source: "重要公告", categories: ["教務"], topics: [], title: "下學期多元選修選課說明",
             content: "一、選課時間：\(day(1))中午12時起至\(day(5))晚上10時止。\n二、請至校務系統填選至少 5 個志願，未填者由系統分配。\n三、課程介紹影片已放在圖書館網頁。"),
        Item(hoursAgo: 28, source: "學生", categories: ["比賽"], topics: [], title: "校內英語演講比賽",
             content: "一、比賽日期：\(day(16))下午1時，地點在演藝廳。\n二、每班推派 1 至 2 名，請於\(day(8))前向學藝股長登記。\n三、演講時間 3 分鐘，題目自訂。"),
        Item(hoursAgo: 47, source: "來文公告", categories: ["比賽"], topics: [], title: "全國高中程式設計挑戰賽",
             content: "一、每隊 2 至 3 人，須為同校學生。\n二、報名至\(day(10))止，採線上報名。\n三、初賽於\(day(24))上午10時線上舉行，前 30 名進入決賽。"),
        Item(hoursAgo: 52, source: "學生", categories: ["輔導"], topics: [], title: "大學科系探索講座",
             content: "一、時間：\(day(7))中午12時10分至13時，地點在視聽教室。\n二、邀請三位畢業校友分享資訊、設計、護理科系的學習經驗。\n三、自由參加，可以帶午餐入場。"),
        Item(hoursAgo: 74, source: "重要公告", categories: ["學務"], topics: [], title: "社團成果發表會",
             content: "一、時間：\(day(20))下午1時至5時，地點在活動中心。\n二、表演社團請於\(day(9))放學前把節目表交到學務處。\n三、當天請穿著校服或社服。"),
        Item(hoursAgo: 98, source: "學生", categories: ["教務"], topics: [], title: "圖書館寒假借書說明",
             content: "一、寒假借書每人可借 10 本，開學後第一週歸還即可。\n二、寒假期間開館時間為週一至週四上午 9 時至下午 4 時。\n三、逾期未還者，下學期停止借書兩週。"),
        Item(hoursAgo: 120, source: "學生", categories: ["獎學金"], topics: [], title: "校內獎學金得獎名單",
             content: "恭喜本學期校內獎學金得獎同學，名單公布於穿堂。獎狀將於朝會頒發。"),
        Item(hoursAgo: 150, source: "重要公告", categories: ["學務"], topics: ["停課"], title: "颱風停課與補課說明",
             content: "若宣布停課，請以本頁與校網公告為準。停課期間課程改為線上補充教材，不列入出缺席。"),
        Item(hoursAgo: 170, source: "來文公告", categories: ["輔導"], topics: [], title: "青少年心理健康週活動",
             content: "輔導室於中午時段開放紓壓小站，提供手作、桌遊與一對一談話，不需要預約。"),
    ]
}
#endif
