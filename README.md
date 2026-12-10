# PrimeDonut

**語言 / Language**：[繁體中文](README.md) · [简体中文](README.zh-CN.md) · [English](README.en.md) · [日本語](README.ja.md) · [한국어](README.ko.md)

原生 iOS 多引擎音樂 App — 把 **Spotify、YouTube Music、Apple Music、網易雲音樂** 四個平台的歌單與播放整合在同一個 App 裡，靈感來自 BeansMusic 的極簡黑色風格與高度 DIY 的播放器介面。

> **個人研究專案**，自用性質，不上架 App Store。非任何平台的官方客戶端。

## 功能特色

- **四平台整合**：在單一 App 內瀏覽、搜尋與播放四個平台的歌曲與歌單
- **跨平台配對／切換音源**：同一首歌可在平台間自動配對（ISRC + 標題／藝人相似度），播放失敗時依序備援
- **極致 DIY 播放器**：主題配色、桌布、版面編輯、進度條樣式、自訂字體
- **動態歌詞**：3D 傾斜等歌詞樣式、逐行同步、翻譯歌詞、歌詞來源聚合（LRCLIB 等）
- **四語系介面**：繁體中文、簡體中文、英文、日文（String Catalog，含完整覆蓋率測試）
- **極簡黑色 UI**：發現／搜尋／媒體庫／我 四個分頁 + 浮動 MiniPlayer

## 播放架構

播放由 `UnifiedPlaybackCoordinator` 統一調度，每個平台實作 `PlaybackEngine` 協定，備援順序為 **Spotify → Apple Music → 網易雲音樂**：

| 平台 | 播放方式 |
| --- | --- |
| Spotify | 官方 SpotifyiOS SDK（App Remote），透過 Spotify App 播放完整歌曲 |
| YouTube Music | WKWebView 全頁網頁播放器（music.youtube.com + 登入 cookie），內建去廣告 userscript |
| Apple Music | MusicKit |
| 網易雲音樂 | AVPlayer 直連串流 |
| 兜底 | iTunes 30 秒預覽 |

分層結構：`Features`（UI）→ `Domain`（模型與協定）→ `Services`（平台 Provider、播放引擎、歌詞、安全）→ `Persistence`（SwiftData 資料庫與設定）。

## 環境需求

- Xcode（專案以 XcodeGen 的 `project.yml` 生成），iOS 17+ 部署目標，Swift 6
- 你自己的各平台開發者憑證（見下方設定）— 本 repo **不含任何金鑰**

## 設定

1. 把 `PrimeDonut/Resources/Secrets.example.plist` 複製為 `Secrets.local.plist`，填入你自己的值（Spotify Client ID／Secret、YouTube Data API Key 等）。`Secrets.local.plist` 已被 `.gitignore` 排除，不會進版控。
2. 或在 App 內「我」的頁面逐一登入各平台（Spotify 走官方 App 授權、YouTube Music／網易雲走 Web 登入取得 cookie）。
3. 所有憑證在執行時只存放在裝置 Keychain。

## 建置與測試

```text
open PrimeDonut.xcodeproj   # 或以 XcodeGen 依 project.yml 重新生成
# Xcode 內 Run（Cmd+R）安裝到裝置
# 測試：Cmd+U（58 個測試，含播放調度、跨平台配對、本地化覆蓋率）
```

## 專案結構

```text
PrimeDonut/
  App/           App 入口、相依性組裝（AppDependencies）、本地化管理
  Features/      Discover / Search / Library / Player / Profile / Settings / Auth / Root
  Domain/        Models 與 Protocols（PlaybackEngine、MusicPlatformProvider）
  Services/      Playback / Providers / Lyrics / Security（Keychain）
  Persistence/   SwiftData 模型、LibraryActor、ConfigStore
  Resources/     Localizable.xcstrings、Assets、Secrets 範例
PrimeDonutTests/ 對應各模組的單元測試
docs/            設計文件與開發紀錄
```

## 注意事項

- 本專案為個人研究用途，使用各平台的公開或非官方介面；使用時請自行遵守各平台的服務條款。
- YouTube Music 網頁播放與網易雲介面屬於研究性實作，平台改版可能使其失效。
- 本 repo 為一次性快照上傳：不含本機 Git 歷史；二進位資源（App 圖示 PNG、示範音訊 WAV）未包含在快照內，其餘原始碼與文件完整。
- 授權：個人研究專案，未指定授權條款（保留所有權利）。

---

**PrimeDonut** — a personal-research iOS music app unifying Spotify, YouTube Music, Apple Music and NetEase Cloud Music playlists and playback in one native client, with cross-platform track matching, a BeansMusic-style minimal black UI, DIY player visuals and dynamic lyrics. Not an official client of any platform; no credentials are included.
