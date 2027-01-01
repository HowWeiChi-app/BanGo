# 校板 BanGo

校板 BanGo 是高中校網公告 App，把五所高中的公告整理到 iPhone 和 Android，並過濾出跟學生有關的內容。師大附中的新公告也會發到 Discord 頻道。

高中生自主學習專案，企劃見 [docs/PLAN.md](docs/PLAN.md)。

## 怎麼運作

```
師大附中校網 RSS（重要公告、學生、來文公告、行事曆）
  ↓ GitHub Actions 每 10 分鐘抓一次（.github/workflows/scrape.yml）
scraper/：分類、排除跟學生無關的、找出新公告
  ├→ Discord 頻道：發新公告
  └→ scraper/data/notices.json：存最近 300 則公告
        ↓
app/：Android App 下載 notices.json 顯示
```

## 專案結構

| 路徑 | 內容 |
|---|---|
| `ios/` | iPhone App（原生 SwiftUI、Liquid Glass），程式碼在 `ios/BanGo/` |
| `app/` | Android App（Flutter），程式碼在 `app/lib/` |
| `scraper/` | 校網爬蟲。**校網改版時通常改 `parser.py`，調整關鍵字改 `filters.py` 最上面的表**，完整流程在 `run.py` |
| `scraper/data/` | 爬蟲的資料（GitHub Actions 自動更新，不要手動改） |
| `tools/` | `build_release.sh` 編譯要發布的 APK 和 IPA |
| `docs/` | 企劃和設定說明 |
| `.github/workflows/` | 三個自動化流程：抓公告、編譯 Android App、編譯 iPhone App |
| `dist/` | 本機的發版輸出，不進 repo |

## 爬蟲

需要 Python 3.10 以上，不用裝任何套件。

```bash
cd scraper
python3 main.py          # 印出最新 20 則公告
python3 main.py 考試     # 只印出「考試」主題
python3 run.py           # 跑一次完整流程（沒設定 DISCORD_WEBHOOK_URL 時只印出、不發送）
python3 -m unittest -v   # 跑測試
```

> **Mac 上出現 `CERTIFICATE_VERIFY_FAILED`**：python.org 版的 Python 沒附根憑證，
> 在指令前面加上 `SSL_CERT_FILE=/etc/ssl/cert.pem` 就好，例如 `SSL_CERT_FILE=/etc/ssl/cert.pem python3 main.py`。

### Discord 測試訊息

到 GitHub 的 Actions 分頁 → 「抓校網公告」→「Run workflow」，勾選「發一則測試訊息」再執行，
頻道收到訊息就代表 webhook 設定正確。

## App

### 下載

測試版的 APK 和 IPA 在 [Releases](https://github.com/HowWeiChi-app/BanGo/releases)。之後發的 APK 只支援 64 位元 ARM（arm64）手機。APK 傳到 Android 手機安裝（要允許「安裝不明來源的應用程式」），IPA 用 [Sideloadly](https://sideloadly.io) 或 [AltStore](https://altstore.io) 以自己的 Apple ID 簽名安裝。

### 在自己電腦上開發

1. 安裝 [Flutter](https://docs.flutter.dev/get-started/install) 和 Android Studio。
2. 產生 Android 專案檔（第一次要做；`android/` 不在 repo 裡）：
   ```bash
   cd app
   bash tool/prepare_android.sh
   ```
3. 接上手機或開模擬器，執行 `flutter run`。
4. 跑測試：`flutter test`

### iPhone 版（`ios/`，原生 SwiftUI）

iPhone 版**另外用 SwiftUI 寫**，不是 Flutter。排版參考 RSS 閱讀器：沒有下方分頁列，
一層一層點進去「側邊欄 → 公告時間軸 → 公告內頁」，打開時直接停在「我的公告」；設定從側邊欄左上角彈出。手勢：三層頁面左右並排，往右拉回上一層、在側邊欄往左拉回到上次看的分類，頁面都跟著手指走，每頁的工具列跟著頁面一起滑，移動中的頁面外圈有亮邊和陰影；在內頁往左滑，換到時間軸上面那則（比較新的）公告。時間軸捲下去後，點左上角的標題可以跳回最上面或上次讀到的地方；長按一則公告跳出自己畫的玻璃選單（閱讀原文、複製連結、分享）。設定裡可以切換語言（中文／English）、字體（系統、圓體、襯線、等寬）和顏色（預設是青綠色配米白紙的「校板」），做法比照 JuanGo。
玻璃效果用 iOS 26 起蘋果官方的 Liquid Glass：工具列按鈕、選單由系統自動變成玻璃。換頁沒有用系統的導覽堆疊，是自己做的並排頁面（`ios/BanGo/PageStack.swift`）。
資料跟 Android 一樣讀同一份 `notices.json`。
**還沒有推播**，要打開 App 下拉更新。需要 iOS 26 以上。

GitHub Actions 只確認能編譯，要裝到手機上得在自己的 Mac 用 Xcode 簽名：

1. 用 Xcode（26 以上）打開 `ios/BanGo.xcodeproj`。
2. 左邊點「BanGo」→「Signing & Capabilities」→ Team 選你自己的 Apple ID（Personal Team）。
   Bundle Identifier 如果顯示已被使用，在後面加幾個字改成獨一無二的。
3. iPhone 接上 Mac，上方選你的 iPhone，按 ▶︎。
4. 第一次打開會顯示「未受信任的開發者」：iPhone「設定」→「一般」→「VPN 與裝置管理」→ 信任你的 Apple ID。

⚠️ 免費 Apple ID 簽的 App **7 天後會打不開**，要重新按一次 ▶︎。
要發給其他同學（TestFlight）需要 US$99/年的 Apple 開發者帳號，見 [docs/PLAN.md](docs/PLAN.md) 第 6 節。

### 畫面

- **我的公告**：只顯示你在設定裡訂閱的類別或主題（預設：教務、學務、#考試、#停課）
- **全部公告**：所有公告，可以依類別或主題篩選（iPhone 版在側邊欄選類別、主題或來源）；跟學生無關的公告預設隱藏
- **設定**：開關要訂閱的類別和主題

點任何一則公告會打開校網原文。iPhone 版先進到公告內頁，按「原文」才在 App 裡打開，從右邊推進來，從螢幕左邊緣往右滑就回來。
兩個版本功能一樣，排版一樣。

## 發版

1. 改版本號：`app/pubspec.yaml` 的 `version`（例如 `0.2.0+4`），以及 `ios/BanGo.xcodeproj` 的 `MARKETING_VERSION` 和 `CURRENT_PROJECT_VERSION`。兩個平台的版本要相同，`+` 後面的數字每版都要變大，手機才能直接更新。
2. 在 repo 根目錄編譯。Android 只包 arm64。指令會跑檢查和測試，再把 APK、IPA 放到 `dist/release/`，最後印出 SHA-256。

   ```bash
   bash tools/build_release.sh
   ```

3. 到 GitHub Releases 建立 `v` 開頭的版本，附上這兩個檔案。測試版要勾選 Pre-release。

Android 版要用同一把簽名金鑰編譯，已安裝的手機才能直接更新，所以發版都在同一台電腦上做。

## 給同學試用

使用說明在 [docs/for-classmates.md](docs/for-classmates.md)（發出去前要先填 Discord 邀請連結和回饋方式）。

## 授權

程式碼以 [PolyForm Noncommercial License 1.0.0](https://polyformproject.org/licenses/noncommercial/1.0.0) 授權（全文見 `LICENSE`）：可以免費使用、修改和分享，但不能用在商業用途。校網公告的著作權屬於各校和原作者。

## 還沒做的

- 手機推播（需要建立 Firebase 專案，見 [docs/PLAN.md](docs/PLAN.md)）
- iPhone 版的推播（需要 Apple 付費開發者帳號）
