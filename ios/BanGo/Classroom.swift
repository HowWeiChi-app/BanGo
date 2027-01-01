// Google Classroom：用學校帳號登入後，把還沒交、還沒過期的作業放進代理人的「接下來要做的事」。
//
// 現在是關著的：Classroom.clientID 是空的時候，設定裡不會出現這一列，也不會連到 Google。
// 要打開：在 Google Cloud Console 建一個 OAuth 用戶端（類型選 iOS，套件 ID 填 io.github.howweichi.bango），
// 打開 Classroom API，把用戶端 ID 貼到下面的 clientID。
// 學校的 Google 管理員可以禁止學生帳號授權給外部 App（登入時會看到「已封鎖存取權」、admin_policy_enforced），
// 那間學校的學生就連不上，要請學校把校板加進允許名單。
//
// 只要兩個唯讀權限：看自己的課程、看自己的作業和繳交狀態。不會改任何東西。
// 登入用系統的網頁登入視窗（ASWebAuthenticationSession），帳號密碼是在 Google 的頁面輸入，校板拿不到；
// 拿到的 token 存在 iPhone 的鑰匙圈，作業存在手機上，都不會上傳。中斷連結會撤銷授權並刪掉兩者。

import AuthenticationServices
import CryptoKit
import Foundation
import Observation
import Security
import SwiftUI

nonisolated enum Classroom {
    /// Google Cloud Console 的 iOS 用戶端 ID，例如 "1234-abcd.apps.googleusercontent.com"。空的就是關著
    static let clientID = ""

    static var isEnabled: Bool { !clientID.isEmpty }

    /// 用戶端 ID 倒過來寫的網址開頭，Google 登入完用它回到 App
    static var callbackScheme: String {
        "com.googleusercontent.apps." + clientID.replacingOccurrences(of: ".apps.googleusercontent.com", with: "")
    }
    static var redirectURI: String { callbackScheme + ":/oauth2redirect" }

    static let scopes = [
        "https://www.googleapis.com/auth/classroom.courses.readonly",
        "https://www.googleapis.com/auth/classroom.coursework.me.readonly",
    ]

    // MARK: - 從 API 回來的資料（只留用得到的欄位）

    struct Course: Decodable { let id: String; let name: String }
    struct CourseList: Decodable { let courses: [Course]?; let nextPageToken: String? }

    /// 日期、時間都是 UTC；值是 0 的欄位 Google 會省略（例如 00:00 會整個沒有 hours、minutes）
    struct DueDate: Decodable { let year: Int?; let month: Int?; let day: Int? }
    struct DueTime: Decodable { let hours: Int?; let minutes: Int? }
    struct Work: Decodable {
        let id: String
        let courseId: String
        let title: String?
        let description: String?
        let alternateLink: String?
        let dueDate: DueDate?
        let dueTime: DueTime?
    }
    struct WorkList: Decodable { let courseWork: [Work]?; let nextPageToken: String? }

    /// courseWorkId 只在同一門課裡不重複，所以要連 courseId 一起比
    struct Submission: Decodable { var courseId: String?; let courseWorkId: String; let state: String? }
    struct SubmissionList: Decodable { let studentSubmissions: [Submission]?; let nextPageToken: String? }

    // MARK: - 換成待辦

    /// 截止的那一刻。Google 給的是 UTC；沒寫時間時 Google 文件說算 23:59
    static func due(_ date: DueDate?, _ time: DueTime?) -> Date? {
        guard let date, let year = date.year, let month = date.month, let day = date.day else { return nil }
        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = TimeZone(identifier: "UTC")!
        let parts = DateComponents(year: year, month: month, day: day,
                                   hour: time == nil ? 23 : time?.hours ?? 0, minute: time == nil ? 59 : time?.minutes ?? 0)
        return utc.date(from: parts)
    }

    /// 已經交了（或老師已經發回）的就不用再做
    static func isDone(_ state: String?) -> Bool {
        state == "TURNED_IN" || state == "RETURNED" || state == "STUDENT_EDITED_AFTER_TURN_IN"
    }

    /// 授權有沒有給夠：要能看課程，也要能看自己的作業。看作業的權限 Google 有兩個名字，哪個都算
    static func hasNeededScopes(_ granted: String?) -> Bool {
        let scopes = Set((granted ?? "").split(separator: " ").map(String.init))
        let base = "https://www.googleapis.com/auth/"
        let courses = scopes.contains(base + "classroom.courses.readonly") || scopes.contains(base + "classroom.courses")
        let work = ["classroom.coursework.me.readonly", "classroom.coursework.me", "classroom.student-submissions.me.readonly"]
            .contains { scopes.contains(base + $0) }
        return courses && work
    }

    /// 還沒交、有截止日、還沒過期的作業，一份一件待辦
    static func tasks(courses: [Course], works: [Work], submissions: [Submission], now: Date = .now) -> [AgentTask] {
        let names = Dictionary(courses.map { ($0.id, $0.name) }) { first, _ in first }
        let done = Set(submissions.filter { isDone($0.state) }.map { "\($0.courseId ?? "")/\($0.courseWorkId)" })
        return works.compactMap { work in
            guard !done.contains("\(work.courseId)/\(work.id)"), let date = due(work.dueDate, work.dueTime), date >= now else { return nil }
            let firstLine = work.description?.split(whereSeparator: \.isNewline).first.map(String.init) ?? ""
            return AgentTask(noticeID: "classroom:\(work.courseId)/\(work.id)",
                             title: work.title ?? "", date: date, hasTime: true, isDeadline: true,
                             quote: firstLine, link: work.alternateLink.flatMap(URL.init(string:)),
                             source: names[work.courseId] ?? "Google Classroom")
        }
        .sorted { $0.date < $1.date }
    }
}

/// 登入狀態和抓下來的作業
@Observable
final class ClassroomStore {
    enum Failure: Equatable { case cancelled, missingScopes, signedOut, denied, network }

    private(set) var tasks: [AgentTask] = []
    private(set) var isSignedIn = false
    private(set) var isLoading = false
    private(set) var failure: Failure?
    private(set) var lastSynced: Date?

    private struct Saved: Codable { var tasks: [AgentTask]; var lastSynced: Date? }
    private static let fileURL = URL.applicationSupportDirectory.appending(path: "classroom.json")
    @ObservationIgnored private var accessToken: (token: String, expires: Date)?
    /// 每次登入、中斷連結就換一個：中斷連結時還在跑的更新，回來後看到不一樣就不寫入
    @ObservationIgnored private var generation = UUID()

    init() {
        guard Classroom.isEnabled else { return }
        isSignedIn = Keychain.read() != nil
        if isSignedIn, let data = try? Data(contentsOf: Self.fileURL), let saved = try? JSONDecoder().decode(Saved.self, from: data) {
            tasks = saved.tasks
            lastSynced = saved.lastSynced
        }
    }

    /// 還沒過期的作業（代理人的待辦用）
    var upcoming: [AgentTask] { tasks.filter { !$0.isOver() } }

    // MARK: 登入

    /// 打開 Google 的登入頁。session 是畫面那邊的 @Environment(\.webAuthenticationSession)
    func signIn(with session: WebAuthenticationSession) async {
        guard Classroom.isEnabled else { return }
        failure = nil
        let verifier = Self.randomVerifier()
        let challenge = Data(SHA256.hash(data: Data(verifier.utf8))).base64URL
        let state = UUID().uuidString
        var url = URLComponents(string: "https://accounts.google.com/o/oauth2/v2/auth")!
        url.queryItems = [
            .init(name: "client_id", value: Classroom.clientID),
            .init(name: "redirect_uri", value: Classroom.redirectURI),
            .init(name: "response_type", value: "code"),
            .init(name: "scope", value: Classroom.scopes.joined(separator: " ")),
            .init(name: "code_challenge", value: challenge),
            .init(name: "code_challenge_method", value: "S256"),
            .init(name: "state", value: state),
        ]
        // 學校擋住時，Google 是在它自己的頁面顯示「已封鎖存取權」，App 這邊只會看到使用者把視窗關掉
        guard let callback = try? await session.authenticate(using: url.url!, callbackURLScheme: Classroom.callbackScheme,
                                                              preferredBrowserSession: .shared),
              let items = URLComponents(url: callback, resolvingAgainstBaseURL: false)?.queryItems,
              items.first(where: { $0.name == "state" })?.value == state,
              let code = items.first(where: { $0.name == "code" })?.value
        else { failure = .cancelled; return }

        guard let reply = try? await Self.token([
            "client_id": Classroom.clientID, "code": code, "code_verifier": verifier,
            "grant_type": "authorization_code", "redirect_uri": Classroom.redirectURI,
        ]) else { failure = .network; return }
        // 使用者可以只勾一部分權限；少了哪個就抓不到作業
        guard Classroom.hasNeededScopes(reply.scope), let refreshToken = reply.refresh_token else {
            await Self.revoke(reply.access_token)
            failure = .missingScopes
            return
        }
        Keychain.save(refreshToken)
        generation = UUID()
        accessToken = (reply.access_token, .now.addingTimeInterval(Double(reply.expires_in ?? 3600) - 60))
        isSignedIn = true
        await refresh()
    }

    /// 中斷連結：撤銷授權，刪掉 token 和作業
    func signOut() async {
        let refreshToken = Keychain.read()
        Keychain.delete()
        generation = UUID()
        accessToken = nil
        isSignedIn = false
        tasks = []
        lastSynced = nil
        failure = nil
        try? FileManager.default.removeItem(at: Self.fileURL)
        if let refreshToken { await Self.revoke(refreshToken) }
    }

    // MARK: 抓作業

    /// 30 分鐘內抓過就不重抓
    func refreshIfStale() async {
        guard isSignedIn, !isLoading else { return }
        if let lastSynced, Date.now.timeIntervalSince(lastSynced) < 30 * 60 { return }
        await refresh()
    }

    func refresh() async {
        guard isSignedIn, !isLoading else { return }
        isLoading = true
        defer { isLoading = false }
        let current = generation
        do {
            let token = try await validToken()
            let courses: [Classroom.Course] = try await Self.pages(token, "courses", ["studentId": "me", "courseStates": "ACTIVE", "pageSize": "100"]) {
                (try JSONDecoder().decode(Classroom.CourseList.self, from: $0)).pair { $0.courses }
            }
            var works: [Classroom.Work] = [], submissions: [Classroom.Submission] = []
            for course in courses {
                works += try await Self.pages(token, "courses/\(course.id)/courseWork", ["orderBy": "dueDate desc", "pageSize": "100"]) {
                    (try JSONDecoder().decode(Classroom.WorkList.self, from: $0)).pair { $0.courseWork }
                }
                let mine: [Classroom.Submission] = try await Self.pages(token, "courses/\(course.id)/courseWork/-/studentSubmissions", ["userId": "me", "pageSize": "100"]) {
                    (try JSONDecoder().decode(Classroom.SubmissionList.self, from: $0)).pair { $0.studentSubmissions }
                }
                submissions += mine.map { var s = $0; s.courseId = course.id; return s }
            }
            guard generation == current, isSignedIn else { return }  // 抓的時候被中斷連結了
            tasks = Classroom.tasks(courses: courses, works: works, submissions: submissions)
            lastSynced = .now
            failure = nil
            try? FileManager.default.createDirectory(at: .applicationSupportDirectory, withIntermediateDirectories: true)
            try? JSONEncoder().encode(Saved(tasks: tasks, lastSynced: lastSynced)).write(to: Self.fileURL, options: .atomic)
        } catch ClassroomError.signedOut {
            // 授權被撤銷或過期：清掉，請使用者重新連結
            guard generation == current else { return }
            await signOut()
            failure = .signedOut
        } catch ClassroomError.denied {
            if generation == current { failure = .denied }
        } catch is CancellationError {
            // 離開頁面、任務被取消：不算失敗
        } catch let error as URLError where error.code == .cancelled {
        } catch {
            failure = .network  // 沒網路：先留著上次的作業
        }
    }

    private func validToken() async throws -> String {
        if let accessToken, accessToken.expires > .now { return accessToken.token }
        guard let refreshToken = Keychain.read() else { throw ClassroomError.signedOut }
        let reply: TokenReply
        do {
            reply = try await Self.token(["client_id": Classroom.clientID, "refresh_token": refreshToken, "grant_type": "refresh_token"])
        } catch ClassroomError.rejected {
            throw ClassroomError.signedOut
        }
        accessToken = (reply.access_token, .now.addingTimeInterval(Double(reply.expires_in ?? 3600) - 60))
        return reply.access_token
    }

    // MARK: 網路

    private enum ClassroomError: Error { case signedOut, rejected, denied, network }

    private struct TokenReply: Decodable {
        let access_token: String
        let expires_in: Int?
        let refresh_token: String?
        let scope: String?
    }

    private static func token(_ form: [String: String]) async throws -> TokenReply {
        var request = URLRequest(url: URL(string: "https://oauth2.googleapis.com/token")!)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        request.httpBody = formBody(form)
        let (data, response) = try await URLSession.shared.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        // 400 invalid_grant：refresh token 被撤銷或過期
        if status == 400 || status == 401 { throw ClassroomError.rejected }
        guard status == 200 else { throw ClassroomError.network }
        return try JSONDecoder().decode(TokenReply.self, from: data)
    }

    private static func revoke(_ token: String) async {
        var request = URLRequest(url: URL(string: "https://oauth2.googleapis.com/revoke")!)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        request.httpBody = formBody(["token": token])
        _ = try? await URLSession.shared.data(for: request)
    }

    /// 一頁一頁抓到沒有 nextPageToken
    private static func pages<T>(_ token: String, _ path: String, _ query: [String: String],
                                 decode: (Data) throws -> ([T], String?)) async throws -> [T] {
        var all: [T] = [], next: String?
        repeat {
            var url = URLComponents(string: "https://classroom.googleapis.com/v1/" + path)!
            url.queryItems = query.map { URLQueryItem(name: $0.key, value: $0.value) } + (next.map { [URLQueryItem(name: "pageToken", value: $0)] } ?? [])
            var request = URLRequest(url: url.url!)
            request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
            let (data, response) = try await URLSession.shared.data(for: request)
            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            if status == 401 { throw ClassroomError.signedOut }
            // 403：這個帳號不能用 Classroom API（學校沒開、權限不夠）
            if status == 403 { throw ClassroomError.denied }
            guard status == 200 else { throw ClassroomError.network }
            let (items, token) = try decode(data)
            all += items
            next = token
        } while next != nil
        return all
    }

    private static func formBody(_ form: [String: String]) -> Data {
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._~")
        return Data(form.map { "\($0.key)=\($0.value.addingPercentEncoding(withAllowedCharacters: allowed)!)" }.joined(separator: "&").utf8)
    }

    private static func randomVerifier() -> String {
        var bytes = [UInt8](repeating: 0, count: 32)
        _ = SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes)
        return Data(bytes).base64URL  // 43 個字
    }
}

private protocol Paged { var nextPageToken: String? { get } }
extension Classroom.CourseList: Paged {}
extension Classroom.WorkList: Paged {}
extension Classroom.SubmissionList: Paged {}
private extension Paged {
    func pair<T>(_ items: (Self) -> [T]?) -> ([T], String?) { (items(self) ?? [], nextPageToken) }
}

private extension Data {
    var base64URL: String {
        base64EncodedString().replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "")
    }
}

/// refresh token 存在鑰匙圈，只有這台 iPhone 解鎖後讀得到，不會跟著備份到別台
private enum Keychain {
    private static let query: [String: Any] = [
        kSecClass as String: kSecClassGenericPassword,
        kSecAttrService as String: "io.github.howweichi.bango.classroom",
        kSecAttrAccount as String: "refresh_token",
    ]

    static func read() -> String? {
        var item: CFTypeRef?
        let found = SecItemCopyMatching(query.merging([kSecReturnData as String: true]) { $1 } as CFDictionary, &item)
        guard found == errSecSuccess, let data = item as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    static func save(_ token: String) {
        delete()
        SecItemAdd(query.merging([kSecValueData as String: Data(token.utf8),
                                  kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly]) { $1 } as CFDictionary, nil)
    }

    static func delete() { SecItemDelete(query as CFDictionary) }
}
