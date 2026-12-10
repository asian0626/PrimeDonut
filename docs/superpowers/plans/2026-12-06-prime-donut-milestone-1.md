# PrimeDonut Milestone 1 Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** 建立可於 Xcode / iOS Simulator 獨立編譯、測試與完整操作體驗的 `PrimeDonut` Milestone 1 應用程式，涵蓋四語系介面、BeansMusic 級 DIY 視覺與 3D 發光模糊雙語歌詞、統一音樂庫、跨平台配對與切換音源開關、零配置本機／示範音源，以及 Apple Music 與自架網易雲 Gateway 實機引擎。

**Architecture:** 採 Clean Architecture 分層（`Domain` ← `Persistence` / `Services` / `Features`）搭配 `@Observable` MVVM（`@MainActor` UI 狀態＋背景 `actor` / `@ModelActor`），零第三方 UI 相依。資料層以 `SwiftData` 儲存邏輯曲目、唯讀鏡像歌單與本地混合歌單；安全憑證（含由 `.gitignore` 排除的 `Secrets.local.plist` 匯入之 YouTube/Spotify 憑證）一律存於 `KeychainStore`。

**Tech Stack:** Swift 6.3, SwiftUI (iOS 17.0+, `#available(iOS 26, *)` Liquid Glass), SwiftData, AVFoundation, MediaPlayer, MusicKit, CoreImage, CoreText, Swift Testing, XcodeGen.

**Spec:** [`docs/superpowers/specs/2026-12-06-prime-donut-design.md`](../specs/2026-12-06-prime-donut-design.md)

**Scope Split (2 Sequential Plans):**
- **Plan 1（本文件，Milestone 1）**：XcodeGen 專案骨架、Keychain 與 `SecretsBootstrap`、SwiftData 曲庫、4 語系 `Localizable.xcstrings`、全部 DIY 主題／桌布／字體／JSON 備份、歌詞引擎（`LRCParser` + `LRCLIB`）、`LocalAudioProvider` + `AppleMusicProvider` + `NetEaseProvider`、`CrossPlatformMatcher`、`UnifiedPlaybackCoordinator`（`AVPlayerEngine` + `MusicKitEngine`）、完整主畫面與極致 DIY 播放／歌詞頁面。
- **Plan 2（Milestone 2，於本計畫驗收完成後撰寫與執行）**：`SpotifyProvider`（Client Credentials + OAuth PKCE + `SpotifyPlaybackEngine`）、`YouTubeMusicProvider`（API Key + OAuth PKCE + `YouTubeIFrameEngine` 含 `≥ 200×200 pt` 可切換視窗）、四平台平行搜尋整合與 `PrimeDonutLiveActivity` 動態島 Widget Extension。

## Global Constraints

- 最低部署目標 `iOS 17.0+`；Swift 6 嚴格併發模式；使用原生 `@Observable` 與 `SwiftData`（不使用 `ObservableObject` 或 Core Data）。
- 原生 iOS 26 Liquid Glass 以 `#available(iOS 26, *)` 包裝，iOS 17–25 自動降級為 `.ultraThinMaterial` / `.regularMaterial`；**禁止在 `ScrollView` / `List` 內部套用 `.glassEffect`**，玻璃按鈕使用無外框基礎 SF Symbols（例如 `plus`、`xmark`、`play.fill`）。
- **四語系完整覆蓋**：所有使用者可見字串必須定義於 `PrimeDonut/Resources/Localizable.xcstrings`（`zh-Hant`、`zh-Hans`、`en`、`ja`），禁止硬編碼 UI 文字；透過 `LocalizationManager` 與 `.environment(\.locale, ...)` 免重啟即時切換。
- **嚴禁 DRM 破解、反爬蟲繞過或寫入型遠端歌單 API**：所有平台鏡像歌單（`sourcePlatformRaw != nil`）皆為唯讀快照；所有密鑰禁止寫死於 Swift 原始碼或 Git 追蹤檔案。
- `PlaylistEntry` 反向關聯之刪除規則為 `.nullify`，避免重新同步鏡像歌單時誤刪 `UnifiedTrack` 或破壞其他混合歌單。
- `NowPlayingController` 僅於 `AVPlayerEngine`（及未來的 `YouTubeIFrameEngine`）作用時接管鎖屏與控制中心，於 `MusicKitEngine` 作用時讓出控制權。

## Review Focus

1. **多格式／異常 LRC 時間標籤與空詞兜底**：`[01:02.34]`、`[01:02.345]`、`[01:02:34]`、單行多時間標籤 `[00:10.00][00:40.00]`、無效字串與純音樂（`[00:00.00]純音樂，請欣賞` 或空內容）→ 已釘選於 **Task 4 `LRCParserTests`**。
2. **跨平台配對之繁簡／括號雜訊與 Live 版誤配陷阱**：如 `"晴天 (Live 2024)"`（時長差 `+18s`）必須因時長超過 `±4.0s` 被拒絕，而 `"晴天 (Remastered)"`（繁簡差異／括號標記、時長差 `≤ 4.0s`）應正確配對成功 → 已釘選於 **Task 5 `CrossPlatformMatcherTests`**。
3. **唯讀鏡像歌單重整不誤傷跨平台混合歌單**：當同一首 `UnifiedTrack` 同時存在於網易雲鏡像歌單與使用者自建混合歌單，重新同步鏡像歌單並刪除舊 `PlaylistEntry` 時，該 `UnifiedTrack` 與混合歌單內的條目必須完好保留 → 已釘選於 **Task 2 `LibraryActorTests`**。
4. **快速連點切歌／切換音源之並行取消競爭**：連續呼叫 `play(trackA)` 並於引擎尚未載入完成前立即呼叫 `play(trackB)`，`trackA` 的非同步載入與歌詞擷取任務必須被取消，最終狀態不得被 `trackA` 覆寫 → 已釘選於 **Task 6 `UnifiedPlaybackCoordinatorTests`**。
5. **設定備份 JSON 異常版本與越界佈局數值保護**：匯入不支援的 `schemaVersion` 必須拋出型別化錯誤且保持現有設定不變；匯入越界佈局數值（如 `scale: -2.0`、`offsetY: 50000`）必須安全夾限至有效區間（`scale` `0.6...1.5`，`offset` `-160...160`） → 已釘選於 **Task 3 `ConfigStoreTests`**。

---

### Task 1: XcodeGen 骨架、Domain 核心型別、`KeychainStore` 與 `SecretsBootstrap`

**Files:**
- Create: `project.yml`
- Create: `PrimeDonut/App/PrimeDonutApp.swift`（最小進入點與測試宿主占位）
- Create: `PrimeDonut/Domain/Models/MusicPlatform.swift`
- Create: `PrimeDonut/Domain/Models/TrackSourceBinding.swift`
- Create: `PrimeDonut/Domain/Models/EngineCapabilities.swift`
- Create: `PrimeDonut/Domain/Models/PlaybackState.swift`
- Create: `PrimeDonut/Domain/Models/LyricsModel.swift`
- Create: `PrimeDonut/Services/Security/KeychainStore.swift`
- Create: `PrimeDonut/Services/Security/SecretsBootstrap.swift`
- Test: `PrimeDonutTests/Security/KeychainStoreTests.swift`
- Test: `PrimeDonutTests/Security/SecretsBootstrapTests.swift`

**Interfaces:**
- Produces:
  - `enum MusicPlatform: String, Codable, CaseIterable, Sendable` (`.appleMusic`, `.spotify`, `.youtubeMusic`, `.netease`, `.local`)
  - `struct TrackSourceBinding: Codable, Hashable, Sendable` (`platform`, `externalTrackID`, `streamURLString`, `isrc`, `durationSeconds`, `confidence`)
  - `struct EngineCapabilities: OptionSet, Sendable` (`.playPauseSeek`, `.variableSpeed`, `.backgroundAudio`, `.waveformEnvelope`, `.offlineDownload`)
  - `struct PlaybackState: Sendable, Equatable`、`enum BufferingState: Sendable, Equatable`、`enum LoopMode: String, Codable, CaseIterable, Sendable`（`.sequential`, `.repeatOne`, `.shuffle`）與 `enum AudioQualityTier: String, Codable, CaseIterable, Sendable`（`.standard`, `.higher`, `.exhigh`, `.lossless`, `.hires`）
  - `struct LyricLine: Identifiable, Hashable, Sendable` & `struct LyricsDocument: Hashable, Sendable`
  - `protocol KeychainStoring: Sendable` & `final class KeychainStore: KeychainStoring` (`set(_ value: String, for key: SecretKey) throws`, `get(_ key: SecretKey) throws -> String?`, `delete(_ key: SecretKey) throws`, `hasValue(_ key: SecretKey) -> Bool`)
  - `enum SecretKey: String, CaseIterable, Sendable` (`.youtubeAPIKey`, `.googleOAuthClientID`, `.spotifyClientID`, `.spotifyClientSecret`, `.spotifyRedirectURI`, `.neteaseGatewayBaseURL`, `.neteaseCookie`, `.spotifyAccessToken`, `.spotifyRefreshToken`, `.youtubeAccessToken`)
  - `struct SecretsBootstrap` (`static func importLocalPlistIfNeeded(from bundle: Bundle = .main, into store: KeychainStoring)`)

- [ ] **Step 1: 建立 `project.yml` 骨架與可編譯測試目標，並撰寫失敗的 `KeychainStoreTests` 與 `SecretsBootstrapTests`**
  - 在 `project.yml` 宣告 `PrimeDonut`（`iOS 17.0`、`SWIFT_VERSION: "6.0"`、自動含入 `Secrets.local.plist` 若存在於 `PrimeDonut/Resources/`、`UIBackgroundModes: [audio]`、`CFBundleURLTypes` 含 `primedonut` scheme）與 `PrimeDonutTests`。
  - 於 `KeychainStoreTests`（測試 `InMemoryKeychainStore` 契約及真實 `KeychainStore` 在獨立 `service` prefix 下的 `set`/`get`/覆寫/`delete`）與 `SecretsBootstrapTests` 撰寫斷言：
    - `testImportPopulatesEmptySlotsOnly`：當 Keychain 某 key 為 `nil` 時匯入 plist 內的值；當 Keychain 已有手動覆寫值時，**不得被 plist 覆蓋**；空字串不得寫入 Keychain。

- [ ] **Step 2: 產生 Xcode 專案並執行測試確認失敗**
  - Run: `cd ~/PrimeDonut && xcodegen generate && DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer xcodebuild test -project PrimeDonut.xcodeproj -scheme PrimeDonut -destination 'platform=iOS Simulator,name=iPhone 17' -only-testing:PrimeDonutTests/KeychainStoreTests -only-testing:PrimeDonutTests/SecretsBootstrapTests`
  - Expected: FAIL（`KeychainStore` 與 `SecretsBootstrap` 尚未實作）。

- [ ] **Step 3: 實作 Domain 核心型別、`KeychainStore` 與 `SecretsBootstrap`**
  - `KeychainStore` 依 `swift-security-expert` 規則使用 `kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly`、明確處理 `errSecDuplicateItem`（改以 `SecItemUpdate` 或先刪後寫），嚴格檢查 `OSStatus`。
  - `SecretsBootstrap` 讀取 `Secrets.local.plist`（非空字串才寫入尚無值的 `SecretKey`）。

- [ ] **Step 4: 重新執行測試確認通過**
  - Run: `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer xcodebuild test -project PrimeDonut.xcodeproj -scheme PrimeDonut -destination 'platform=iOS Simulator,name=iPhone 17' -only-testing:PrimeDonutTests/KeychainStoreTests -only-testing:PrimeDonutTests/SecretsBootstrapTests`
  - Expected: PASS。

- [ ] **Step 5: Commit**
  - Run: `git add project.yml PrimeDonut/App PrimeDonut/Domain PrimeDonut/Services/Security PrimeDonutTests/Security && git commit -m "feat: scaffold XcodeGen project, domain models, and Keychain secrets bootstrap"`

---

### Task 2: SwiftData 資料模型與 `@ModelActor LibraryActor`

**Files:**
- Create: `PrimeDonut/Persistence/Models/UnifiedTrack.swift`
- Create: `PrimeDonut/Persistence/Models/UnifiedPlaylist.swift`
- Create: `PrimeDonut/Persistence/Models/PlaylistEntry.swift`
- Create: `PrimeDonut/Persistence/Models/PlaybackHistoryItem.swift`
- Create: `PrimeDonut/Persistence/Models/SavedWallpaper.swift`
- Create: `PrimeDonut/Persistence/PersistenceContainer.swift`
- Create: `PrimeDonut/Persistence/LibraryActor.swift`
- Test: `PrimeDonutTests/Persistence/LibraryActorTests.swift`

**Interfaces:**
- Consumes: `MusicPlatform`, `TrackSourceBinding`
- Produces:
  - `struct UnifiedTrackSnapshot: Sendable, Identifiable, Equatable`（供跨 Actor 與 UI 安全傳遞的 `UnifiedTrack` 值型別快照，含 `id`, `title`, `artist`, `album`, `durationSeconds`, `isrc`, `artworkURLString`, `primarySource`, `preferredOverrideSource`, `bindings`, `isFavorite`）
  - `@Model final class UnifiedTrack`（含 `externalTrackID: String`, `primarySourceRaw: String`, `preferredOverrideSourceRaw: String?`, `bindingsData: Data`, computed `bindings: [TrackSourceBinding]`, `func toSnapshot() -> UnifiedTrackSnapshot`, `isFavorite: Bool`, `playCount: Int`）
  - `@Model final class UnifiedPlaylist`（`sourcePlatformRaw: String?`, `externalPlaylistID: String?`, `@Relationship(deleteRule: .cascade, inverse: \PlaylistEntry.playlist) var entries: [PlaylistEntry]`）
  - `@Model final class PlaylistEntry`（`@Relationship(deleteRule: .nullify) var playlist: UnifiedPlaylist?`, `@Relationship(deleteRule: .nullify) var track: UnifiedTrack?`）
  - `@Model final class PlaybackHistoryItem`, `@Model final class SavedWallpaper`
  - `struct RemoteTrackDTO: Sendable` & `struct RemotePlaylistDTO: Sendable`
  - `@ModelActor actor LibraryActor`：
    - `func syncMirrorPlaylist(_ dto: RemotePlaylistDTO, tracks: [RemoteTrackDTO]) throws -> UUID`
    - `func createCustomPlaylist(name: String, initialTrackIDs: [UUID]) throws -> UUID`
    - `func duplicateAsCustomPlaylist(mirrorPlaylistID: UUID, newName: String) throws -> UUID`
    - `func addTracks(_ trackIDs: [UUID], toCustomPlaylist playlistID: UUID) throws`
    - `func removeEntry(_ entryID: UUID, fromCustomPlaylist playlistID: UUID) throws`
    - `func toggleFavorite(trackID: UUID) throws -> Bool`
    - `func attachBinding(_ binding: TrackSourceBinding, toTrack trackID: UUID, setOverride: Bool) throws`
    - `func recordPlayback(trackID: UUID, playedSource: MusicPlatform) throws`（寫入 `PlaybackHistoryItem` 並遞增 `playCount`）

- [ ] **Step 1: 撰寫失敗的 `LibraryActorTests`（使用記憶體內 `ModelConfiguration(isStoredInMemoryOnly: true)`）**
  - 涵蓋：
    1. `testSyncMirrorPlaylistCreatesAndReplacesEntriesPreservingSharedTrackInMixedPlaylist`（**Review Focus #3**）：同一首 `UnifiedTrack` 同時屬於鏡像歌單 A 與自建混合歌單 B；當鏡像歌單 A 以較少曲目重新同步後，A 僅剩新曲目，但 `UnifiedTrack` 與混合歌單 B 的條目必須完好保留。
    2. `testRejectsDirectMutationOnReadOnlyMirrorPlaylist`：呼叫 `addTracks` 或 `removeEntry` 至 `sourcePlatformRaw != nil` 歌單時拋出 `LibraryError.readOnlyMirrorPlaylist`。
    3. `testDuplicateAsCustomPlaylistCreatesEditableCopy`：複製鏡像歌單後 `sourcePlatformRaw == nil` 且保有相同曲目順序。

- [ ] **Step 2: 執行測試確認失敗**
  - Run: `cd ~/PrimeDonut && xcodegen generate && DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer xcodebuild test -project PrimeDonut.xcodeproj -scheme PrimeDonut -destination 'platform=iOS Simulator,name=iPhone 17' -only-testing:PrimeDonutTests/LibraryActorTests`
  - Expected: FAIL。

- [ ] **Step 3: 實作 SwiftData 模型、`PersistenceContainer` 與 `LibraryActor`**
  - 遵循 `swiftdata-pro` 規則：所有 `#Predicate` 檢查空集合使用 `!array.isEmpty`；以 `(primarySourceRaw, externalTrackID)` 做去重 upsert；鏡像更新先將舊 `PlaylistEntry` 刪除並驗證關聯為 `.nullify`。

- [ ] **Step 4: 重新執行測試確認通過**
  - Run: `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer xcodebuild test -project PrimeDonut.xcodeproj -scheme PrimeDonut -destination 'platform=iOS Simulator,name=iPhone 17' -only-testing:PrimeDonutTests/LibraryActorTests`
  - Expected: PASS。

- [ ] **Step 5: Commit**
  - Run: `git add PrimeDonut/Persistence PrimeDonutTests/Persistence && git commit -m "feat: implement SwiftData schema and LibraryActor with read-only mirror sync"`

---

### Task 3: 四語系本地化系統、DIY 外觀設定模型與 JSON 備份還原

**Files:**
- Create: `PrimeDonut/Resources/Localizable.xcstrings`
- Create: `PrimeDonut/App/LocalizationManager.swift`
- Create: `PrimeDonut/DesignSystem/ThemeConfig.swift`
- Create: `PrimeDonut/DesignSystem/PlayerLayoutConfig.swift`
- Create: `PrimeDonut/DesignSystem/LyricsStyleConfig.swift`
- Create: `PrimeDonut/Persistence/ConfigStore.swift`
- Test: `PrimeDonutTests/Persistence/ConfigStoreTests.swift`
- Test: `PrimeDonutTests/App/LocalizationTests.swift`

**Interfaces:**
- Produces:
  - `enum AppLanguage: String, Codable, CaseIterable, Sendable` (`.system`, `.zhHant`, `.zhHans`, `.en`, `.ja`)
  - `@Observable @MainActor final class LocalizationManager` (`selectedLanguage: AppLanguage`, `effectiveLocale: Locale`, `func text(_ key: String.LocalizationValue) -> String`)
  - `enum AccentPreset: String, Codable, CaseIterable, Sendable`（9 套：`.amberGold`, `.tealLake`, `.sakuraPink`, `.starBlue`, `.lavenderPurple`, `.cyberCyan`, `.peachPink`, `.gildedBlack`, `.emeraldGreen`）
  - `enum UISurfaceStyle: String, Codable, CaseIterable, Sendable`（`.softDefault`, `.crystalClear`, `.compactLight`, `.outlinedHighlight`）
  - `enum ProgressBarStyle: String, Codable, CaseIterable, Sendable`（`.shimmer`, `.glow`, `.aurora`, `.wave`）
  - `struct ThemeConfig: Codable, Equatable, Sendable`, `struct PlayerLayoutConfig: Codable, Equatable, Sendable`, `struct LyricsStyleConfig: Codable, Equatable, Sendable`
  - `struct PrimeDonutBackupBundle: Codable, Equatable, Sendable`（`schemaVersion: Int`, `exportedAt: Date`, `language: AppLanguage`, `theme: ThemeConfig`, `playerLayout: PlayerLayoutConfig`, `lyricsStyle: LyricsStyleConfig`, `audioQuality: AudioQualityTier`, `preferPrimaryEngine: Bool`, `preferredPrimaryPlatform: MusicPlatform?`）
  - `@Observable @MainActor final class ConfigStore` (`func exportBackupData() throws -> Data`, `func importBackupData(_ data: Data) throws`, `func resetLayoutToDefault()`)

- [ ] **Step 1: 撰寫失敗的 `ConfigStoreTests` 與 `LocalizationTests`**
  - `ConfigStoreTests` 涵蓋：
    1. `testBackupRoundTripPreservesAllDIYSettingsAndExcludesSecrets`：序列化再反序列化後完整還原主題色、UI 樣式、進度條樣式、3D 歌詞傾斜參數與主力音源偏好，且 JSON 字串不含任何 Keychain Token 欄位。
    2. `testUnsupportedSchemaVersionThrowsAndLeavesStoreUnchanged`（**Review Focus #5**）：匯入 `schemaVersion: 99` 的 JSON 必須拋出 `BackupError.unsupportedSchemaVersion(99)` 且原設定維持不變。
    3. `testOutOfBoundsLayoutValuesAreClampedOnImport`（**Review Focus #5**）：匯入 `scale: -2.0`、`offsetY: 50000` 時，匯入後自動夾限為 `scale == 0.6`、`offsetY == 160.0`。
  - `LocalizationTests` 涵蓋：
    - 解析 `Localizable.xcstrings` JSON，斷言核心 Key 皆同時具備 `zh-Hant`、`zh-Hans`、`en`、`ja` 四語系非空翻譯。

- [ ] **Step 2: 執行測試確認失敗**
  - Run: `cd ~/PrimeDonut && xcodegen generate && DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer xcodebuild test -project PrimeDonut.xcodeproj -scheme PrimeDonut -destination 'platform=iOS Simulator,name=iPhone 17' -only-testing:PrimeDonutTests/ConfigStoreTests -only-testing:PrimeDonutTests/LocalizationTests`
  - Expected: FAIL。

- [ ] **Step 3: 建立完整四語系 `Localizable.xcstrings` 並實作 `LocalizationManager`、DIY 設定模型與 `ConfigStore`**
  - 依 `writing-for-interfaces` 撰寫自然流暢的繁中、簡中、英文、日文詞彙（涵蓋導覽列、發現、搜尋、音樂庫、我的、播放器、歌詞 DIY、主題色、桌布庫、備份還原、平台連線與錯誤提示）。
  - `PlayerLayoutConfig.clamped()` 強制約束：`scale` ∈ `0.6...1.5`、`offsetX/Y` ∈ `-160...160`；`LyricsStyleConfig.clamped()` 約束模糊起始 `0...4` 行、3D 傾斜 `-35...35` 度。

- [ ] **Step 4: 重新執行測試確認通過**
  - Run: `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer xcodebuild test -project PrimeDonut.xcodeproj -scheme PrimeDonut -destination 'platform=iOS Simulator,name=iPhone 17' -only-testing:PrimeDonutTests/ConfigStoreTests -only-testing:PrimeDonutTests/LocalizationTests`
  - Expected: PASS。

- [ ] **Step 5: Commit**
  - Run: `git add PrimeDonut/Resources/Localizable.xcstrings PrimeDonut/App/LocalizationManager.swift PrimeDonut/DesignSystem/ThemeConfig.swift PrimeDonut/DesignSystem/PlayerLayoutConfig.swift PrimeDonut/DesignSystem/LyricsStyleConfig.swift PrimeDonut/Persistence/ConfigStore.swift PrimeDonutTests/Persistence/ConfigStoreTests.swift PrimeDonutTests/App/LocalizationTests.swift && git commit -m "feat: add 4-language localization, DIY configs, and validated JSON backup"`

---

### Task 4: 歌詞引擎（`LRCParser` + `LRCLIBClient` + `LyricsAggregatorService`）與零配置示範曲庫（`LocalAudioProvider`）

**Files:**
- Create: `PrimeDonut/Domain/Protocols/LyricsProvider.swift`
- Create: `PrimeDonut/Services/Lyrics/LRCParser.swift`
- Create: `PrimeDonut/Services/Lyrics/LRCLIBClient.swift`
- Create: `PrimeDonut/Services/Lyrics/LyricsAggregatorService.swift`
- Create: `PrimeDonut/Services/Providers/LocalAudioProvider.swift`
- Create: `PrimeDonut/Resources/DemoAudio/demo_tracks.json` + 3 首合成測試音訊（`.wav`/`.m4a` 短曲，以程式腳本產生含和弦旋律之真實可播音檔，涵蓋繁中/簡中/英/日示範曲）與對應 `.lrc` 雙語歌詞
- Test: `PrimeDonutTests/Lyrics/LRCParserTests.swift`
- Test: `PrimeDonutTests/Lyrics/LyricsAggregatorTests.swift`

**Interfaces:**
- Consumes: `LyricLine`, `LyricsDocument`, `MusicPlatform`, `RemoteTrackDTO`, `RemotePlaylistDTO`, `UnifiedTrackSnapshot`
- Produces:
  - `struct LRCParser` (`static func parse(lrc: String, translationLRC: String? = nil) -> LyricsDocument`, `static func activeLineIndex(in lines: [LyricLine], at time: TimeInterval) -> Int?`)
  - `actor LRCLIBClient` (`func fetchLyrics(title: String, artist: String, album: String?, duration: Double) async throws -> LyricsDocument?`)
  - `actor LyricsAggregatorService` (`func loadLyrics(for track: UnifiedTrackSnapshot, platformLyricsFetcher: ...) async -> LyricsDocument`)
  - `actor LocalAudioProvider`（提供內建示範曲庫與「檔案」App 匯入之本地音軌與同名 `.lrc` 載入）

- [ ] **Step 1: 撰寫失敗的 `LRCParserTests` 與 `LyricsAggregatorTests`**
  - `LRCParserTests` 涵蓋（**Review Focus #1**）：
    1. `testParsesStandardAndThreeDigitAndColonMilliseconds`：`[01:02.34]`, `[01:02.345]`, `[01:02:34]` 皆正確轉換為 `62.34` / `62.345` 秒。
    2. `testExpandsMultipleTimestampsOnSingleLineAndSortsChronologically`：`[00:10.00][00:40.00]Chorus` 展開成兩筆有序 `LyricLine`。
    3. `testMergesTranslationLinesByMatchingTimestampTolerance`：同時間軸（誤差 `≤ 0.25s`）之譯文自動附加至對應 `LyricLine.translation`。
    4. `testMalformedAndInstrumentalInputsNeverCrash`：空字串與 `[au:純音樂]` 回傳 `isInstrumental == true` 或安全空行集合。
  - `LyricsAggregatorTests` 涵蓋：原生平台歌詞優先 → 空缺時回退 `LRCLIBClient`（Mock `URLProtocol`）→ 若仍無回傳乾淨空態 `LyricsDocument`。

- [ ] **Step 2: 執行測試確認失敗**
  - Run: `cd ~/PrimeDonut && xcodegen generate && DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer xcodebuild test -project PrimeDonut.xcodeproj -scheme PrimeDonut -destination 'platform=iOS Simulator,name=iPhone 17' -only-testing:PrimeDonutTests/LRCParserTests -only-testing:PrimeDonutTests/LyricsAggregatorTests`
  - Expected: FAIL。

- [ ] **Step 3: 產生零配置示範音訊檔與實作歌詞服務＋`LocalAudioProvider`**
  - 用 Python 標準庫 `wave`/`struct` 在 `PrimeDonut/Resources/DemoAudio/` 產生 3 首悅耳和弦示範 `.wav` 短曲（免版稅、零外部相依）與含時間軸＋翻譯之 `.lrc`（涵蓋英文、日文、繁/簡中文）。
  - 實作 `LRCParser`、`LRCLIBClient`、`LyricsAggregatorService`、`LocalAudioProvider`。

- [ ] **Step 4: 重新執行測試確認通過**
  - Run: `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer xcodebuild test -project PrimeDonut.xcodeproj -scheme PrimeDonut -destination 'platform=iOS Simulator,name=iPhone 17' -only-testing:PrimeDonutTests/LRCParserTests -only-testing:PrimeDonutTests/LyricsAggregatorTests`
  - Expected: PASS。

- [ ] **Step 5: Commit**
  - Run: `git add PrimeDonut/Domain/Protocols/LyricsProvider.swift PrimeDonut/Services/Lyrics PrimeDonut/Services/Providers/LocalAudioProvider.swift PrimeDonut/Resources/DemoAudio PrimeDonutTests/Lyrics && git commit -m "feat: implement LRC parser, LRCLIB aggregator, and zero-config local demo provider"`

---

### Task 5: 平台統一介面、`AppleMusicProvider`、`NetEaseProvider`（`Binaryify` v4）與 `CrossPlatformMatcher`

**Files:**
- Create: `PrimeDonut/Domain/Protocols/MusicPlatformProvider.swift`
- Create: `PrimeDonut/Services/Providers/AppleMusicProvider.swift`
- Create: `PrimeDonut/Services/Providers/NetEaseProvider.swift`
- Create: `PrimeDonut/Services/Playback/CrossPlatformMatcher.swift`
- Test: `PrimeDonutTests/Providers/NetEaseProviderTests.swift`
- Test: `PrimeDonutTests/Playback/CrossPlatformMatcherTests.swift`

**Interfaces:**
- Consumes: `MusicPlatform`, `TrackSourceBinding`, `AudioQualityTier`, `RemoteTrackDTO`, `RemotePlaylistDTO`, `UnifiedTrackSnapshot`, `KeychainStoring`, `LRCParser`
- Produces:
  - `protocol MusicPlatformProvider: Sendable` (`platform: MusicPlatform`, `isAuthenticated: Bool`, `func fetchPlaylists() async throws -> [RemotePlaylistDTO]`, `func fetchPlaylistTracks(externalPlaylistID: String) async throws -> [RemoteTrackDTO]`, `func searchTracks(query: String, limit: Int) async throws -> [RemoteTrackDTO]`, `func resolvePlayableStreamURL(externalTrackID: String, quality: AudioQualityTier) async throws -> URL?`, `func fetchLyrics(externalTrackID: String) async throws -> LyricsDocument?`)
  - `actor AppleMusicProvider: MusicPlatformProvider`（`MusicAuthorization` + `MusicLibraryRequest` + `MusicCatalogSearchRequest`；於 Simulator / 未授權回傳結構化狀態錯誤）
  - `actor NetEaseProvider: MusicPlatformProvider`（對接可設定 Gateway Base URL 與 `Binaryify` v4 端點：`/login/qr/key`、`/login/qr/create`、`/login/qr/check`、`/user/account`、`/user/playlist`、`/playlist/track/all`、`/recommend/songs`、`/cloudsearch`、`/song/url/v1`、`/lyric/new`）
  - `actor CrossPlatformMatcher` (`func match(track: UnifiedTrackSnapshot, targetPlatform: MusicPlatform, using provider: MusicPlatformProvider) async -> TrackSourceBinding?`, `func searchCandidates(for track: UnifiedTrackSnapshot, across providers: [MusicPlatformProvider]) async -> [TrackSourceBinding]`)

- [ ] **Step 1: 撰寫失敗的 `NetEaseProviderTests` 與 `CrossPlatformMatcherTests`**
  - `NetEaseProviderTests`（透過注入自訂 `URLSession` + `MockURLProtocol`）：驗證 QR 檢查、歌單查詢、歌曲網址（`/song/url/v1`）與原詞＋翻譯（`/lyric/new`）DTO 解析，以及無效 Gateway URL／HTTP 401 錯誤映射。
  - `CrossPlatformMatcherTests`（**Review Focus #2**）：
    1. `testMatchesExactISRCAcrossDifferentTitles`：`ISRC` 完全一致時即刻回傳 `confidence == 1.0` 綁定。
    2. `testRejectsLiveVersionWithDurationMismatchOver4Seconds`：原曲 `"晴天"`（269s）遇候選 `"晴天 (Live 2024)"`（287s，差 18s）必須回傳 `nil`。
    3. `testMatchesNormalizedSimplifiedTraditionalAndRemasteredWithin4Seconds`：原曲 `"晴天"`（269s）遇 `"晴天 (Remastered)"`（271s，差 2s）與繁簡變體應配對成功（`confidence >= 0.85`）。

- [ ] **Step 2: 執行測試確認失敗**
  - Run: `cd ~/PrimeDonut && xcodegen generate && DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer xcodebuild test -project PrimeDonut.xcodeproj -scheme PrimeDonut -destination 'platform=iOS Simulator,name=iPhone 17' -only-testing:PrimeDonutTests/NetEaseProviderTests -only-testing:PrimeDonutTests/CrossPlatformMatcherTests`
  - Expected: FAIL。

- [ ] **Step 3: 實作 `MusicPlatformProvider`、`AppleMusicProvider`、`NetEaseProvider` 與 `CrossPlatformMatcher`**
  - 規範字串清理器（String Normalization）：以 `CFStringTransform` 轉繁／簡一致與全半形正規化、移除常見後綴括號副標、計算名稱相似度與時長誤差（`≤ 4.0s`）。

- [ ] **Step 4: 重新執行測試確認通過**
  - Run: `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer xcodebuild test -project PrimeDonut.xcodeproj -scheme PrimeDonut -destination 'platform=iOS Simulator,name=iPhone 17' -only-testing:PrimeDonutTests/NetEaseProviderTests -only-testing:PrimeDonutTests/CrossPlatformMatcherTests`
  - Expected: PASS。

- [ ] **Step 5: Commit**
  - Run: `git add PrimeDonut/Domain/Protocols/MusicPlatformProvider.swift PrimeDonut/Services/Providers/AppleMusicProvider.swift PrimeDonut/Services/Providers/NetEaseProvider.swift PrimeDonut/Services/Playback/CrossPlatformMatcher.swift PrimeDonutTests/Providers PrimeDonutTests/Playback/CrossPlatformMatcherTests.swift && git commit -m "feat: add Apple Music, NetEase Gateway v4 providers, and cross-platform matcher"`

---

### Task 6: 多引擎播放協調器（`UnifiedPlaybackCoordinator`、`AVPlayerEngine`、`MusicKitEngine` 與背景／鎖屏服務）

**Files:**
- Create: `PrimeDonut/Domain/Protocols/PlaybackEngine.swift`
- Create: `PrimeDonut/Services/Playback/AVPlayerEngine.swift`
- Create: `PrimeDonut/Services/Playback/MusicKitEngine.swift`
- Create: `PrimeDonut/Services/Playback/AudioSessionController.swift`
- Create: `PrimeDonut/Services/Playback/NowPlayingController.swift`
- Create: `PrimeDonut/Services/Playback/SleepTimerService.swift`
- Create: `PrimeDonut/Services/Playback/UnifiedPlaybackCoordinator.swift`
- Test: `PrimeDonutTests/Playback/UnifiedPlaybackCoordinatorTests.swift`

**Interfaces:**
- Consumes: `PlaybackState`, `EngineCapabilities`, `LoopMode`, `AudioQualityTier`, `TrackSourceBinding`, `UnifiedTrackSnapshot`, `CrossPlatformMatcher`, `LyricsAggregatorService`, `LibraryActor`, `ConfigStore`
- Produces:
  - `protocol PlaybackEngine: AnyObject, Sendable` (`var platform: MusicPlatform`, `var capabilities: EngineCapabilities`, `var events: AsyncStream<EngineEvent>`, `func loadAndPlay(binding: TrackSourceBinding, startAt: TimeInterval) async throws`, `func enqueueSameEngineBatch(_ bindings: [TrackSourceBinding]) async`, `func pause() async`, `func resume() async`, `func stop() async`, `func seek(to time: TimeInterval) async`, `func setPlaybackRate(_ rate: Float) async`)
  - `@Observable @MainActor final class UnifiedPlaybackCoordinator`：
    - `private(set) var state: PlaybackState`
    - `private(set) var currentLyrics: LyricsDocument?`
    - `func play(track: UnifiedTrackSnapshot, inQueue queue: [UnifiedTrackSnapshot]) async`
    - `func switchSource(for track: UnifiedTrackSnapshot, to binding: TrackSourceBinding) async`
    - `func togglePlayPause() async`, `func nextTrack() async`, `func previousTrack() async`, `func seek(to seconds: TimeInterval) async`, `func skip(by delta: TimeInterval) async`, `func setRate(_ rate: Float) async`, `func insertNext(_ track: UnifiedTrackSnapshot)`, `func removeFromQueue(at index: Int)`, `func clearQueue()`

- [ ] **Step 1: 撰寫失敗的 `UnifiedPlaybackCoordinatorTests`（搭配 `MockPlaybackEngine`）**
  - 涵蓋：
    1. `testRespectsOverrideBeforePreferPrimaryBeforePrimarySource`：優先順序為 `preferredOverrideSource` > `preferPrimaryEngine` 配對 > `primarySource`。
    2. `testStopsPreviousEngineAndBatchesSamePlatformNextTracks`：跨引擎切歌必先呼叫舊引擎 `stop()`，且同平台連續曲目呼叫 `enqueueSameEngineBatch`。
    3. `testNowPlayingControllerYieldsOwnershipForOutOfProcessMusicKit`：當 `MusicKitEngine` 啟用時 `NowPlayingController` 放棄鎖屏控制寫入；當 `AVPlayerEngine` 啟用時恢復寫入。
    4. `testRapidDoublePlayCancelsEarlierLoadTask`（**Review Focus #4**）：在 `MockPlaybackEngine` 暫停掛起 `trackA` 載入時立刻呼叫 `play(trackB)`，確認 `trackA` 載入被取消、`activeEngine` 與 `state.currentTrack` 最終只停在 `trackB`。

- [ ] **Step 2: 執行測試確認失敗**
  - Run: `cd ~/PrimeDonut && xcodegen generate && DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer xcodebuild test -project PrimeDonut.xcodeproj -scheme PrimeDonut -destination 'platform=iOS Simulator,name=iPhone 17' -only-testing:PrimeDonutTests/UnifiedPlaybackCoordinatorTests`
  - Expected: FAIL。

- [ ] **Step 3: 實作 `AVPlayerEngine`、`MusicKitEngine`、`AudioSessionController`、`NowPlayingController`、`SleepTimerService` 與 `UnifiedPlaybackCoordinator`**
  - `AudioSessionController` 依 `background-execution` 規範設定 `.playback`、`AVAudioSession.interruptionNotification` 與 `routeChangeNotification`（拔出耳機自動暫停）。
  - `UnifiedPlaybackCoordinator` 以單一 `loadTask: Task<Void, Never>?` 取消前一次切歌，確保任何非同步競態不污染最新曲目狀態。

- [ ] **Step 4: 重新執行測試確認通過**
  - Run: `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer xcodebuild test -project PrimeDonut.xcodeproj -scheme PrimeDonut -destination 'platform=iOS Simulator,name=iPhone 17' -only-testing:PrimeDonutTests/UnifiedPlaybackCoordinatorTests`
  - Expected: PASS。

- [ ] **Step 5: Commit**
  - Run: `git add PrimeDonut/Domain/Protocols/PlaybackEngine.swift PrimeDonut/Services/Playback PrimeDonutTests/Playback/UnifiedPlaybackCoordinatorTests.swift && git commit -m "feat: implement multi-engine playback coordinator, AVPlayer/MusicKit engines, and audio session"`

---

### Task 7: 設計系統（Liquid Glass 封裝、動態封面取色、桌布庫存儲與自訂字體）

**Files:**
- Create: `PrimeDonut/DesignSystem/GlassModifiers.swift`
- Create: `PrimeDonut/DesignSystem/CoverPaletteExtractor.swift`
- Create: `PrimeDonut/DesignSystem/CustomFontManager.swift`
- Create: `PrimeDonut/DesignSystem/WallpaperStorageService.swift`
- Test: `PrimeDonutTests/DesignSystem/CoverPaletteTests.swift`

**Interfaces:**
- Consumes: `ThemeConfig`, `SavedWallpaper`, `LibraryActor`
- Produces:
  - `struct CoverPalette: Equatable, Sendable` (`dominant: ColorComponents`, `secondary: ColorComponents`, `highlight: ColorComponents`, `prefersLightForeground: Bool`)
  - `struct CoverPaletteExtractor` (`static func extract(from cgImage: CGImage) -> CoverPalette`)
  - `View` 擴充方法：`func prismGlassButton(prominent: Bool = false, tint: Color? = nil) -> some View`、`func prismGlassSurface(in shape: some Shape) -> some View`、`func prismBottomBar<Content: View>(@ViewBuilder content: () -> Content) -> some View`（內含 `#available(iOS 26, *)` 與舊版材質降級）、`func prismCardSurface(_ style: UISurfaceStyle) -> some View`（供 `ScrollView`/`List` 內部安全使用）
  - `@Observable @MainActor final class CustomFontManager`（透過 `CTFontManagerRegisterFontsForURL` 註冊匯入之 `.ttf`/`.otf`/`.ttc` 並管理可用字體名稱）
  - `actor WallpaperStorageService`（讀寫 `Application Support/Wallpapers/` 下採樣圖檔並搭配 `SavedWallpaper`）

- [ ] **Step 1: 撰寫失敗的 `CoverPaletteTests`**
  - 使用程式動態產生的純紅底 `CGImage`（64×64）與純白底 `CGImage`，驗證：
    1. `testExtractsDominantHueAndSafeForegroundContrast`：純紅封面抽出高飽和紅色主色且 `prefersLightForeground == true`；純白封面回傳高亮度主色且 `prefersLightForeground == false`。

- [ ] **Step 2: 執行測試確認失敗**
  - Run: `cd ~/PrimeDonut && xcodegen generate && DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer xcodebuild test -project PrimeDonut.xcodeproj -scheme PrimeDonut -destination 'platform=iOS Simulator,name=iPhone 17' -only-testing:PrimeDonutTests/CoverPaletteTests`
  - Expected: FAIL。

- [ ] **Step 3: 實作 `GlassModifiers`、`CoverPaletteExtractor`、`CustomFontManager` 與 `WallpaperStorageService`**
  - `GlassModifiers` 嚴格遵守 `swiftui-liquid-glass` 規範（`GlassEffectContainer`、`.buttonStyle(.glass)` / `.glassProminent`、`.safeAreaBar(edge: .bottom)`、`.sharedBackgroundVisibility(.hidden)`、僅限 iOS 26+，舊版降級 `.ultraThinMaterial`）。

- [ ] **Step 4: 重新執行測試確認通過**
  - Run: `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer xcodebuild test -project PrimeDonut.xcodeproj -scheme PrimeDonut -destination 'platform=iOS Simulator,name=iPhone 17' -only-testing:PrimeDonutTests/CoverPaletteTests`
  - Expected: PASS。

- [ ] **Step 5: Commit**
  - Run: `git add PrimeDonut/DesignSystem PrimeDonutTests/DesignSystem && git commit -m "feat: add iOS 26 Liquid Glass modifiers, cover palette extractor, font manager, and wallpaper storage"`

---

### Task 8: App 外殼、引導免責門禁、MiniPlayer 與四大主分頁（發現／搜尋／音樂庫／設定）

**Files:**
- Modify: `PrimeDonut/App/PrimeDonutApp.swift`
- Create: `PrimeDonut/App/AppDependencies.swift`
- Create: `PrimeDonut/Features/Root/RootView.swift`
- Create: `PrimeDonut/Features/Root/OnboardingFlowView.swift`
- Create: `PrimeDonut/Features/Root/MiniPlayerBar.swift`
- Create: `PrimeDonut/Features/Root/GlobalWallpaperBackground.swift`
- Create: `PrimeDonut/Features/Discover/DiscoverView.swift`
- Create: `PrimeDonut/Features/Search/SearchView.swift`
- Create: `PrimeDonut/Features/Library/LibraryView.swift`
- Create: `PrimeDonut/Features/Library/PlaylistDetailView.swift`
- Create: `PrimeDonut/Features/Settings/SettingsView.swift`
- Create: `PrimeDonut/Features/Settings/ThemeSettingsView.swift`
- Create: `PrimeDonut/Features/Settings/WallpaperLibraryView.swift`
- Create: `PrimeDonut/Features/Settings/AccountConnectionsView.swift`
- Create: `PrimeDonut/Features/Settings/LanguageSettingsView.swift`
- Create: `PrimeDonut/Features/Settings/BackupRestoreView.swift`

**Interfaces:**
- Consumes: `AppDependencies`, `ConfigStore`, `LocalizationManager`, `UnifiedPlaybackCoordinator`, `LibraryActor`, `AppleMusicProvider`, `NetEaseProvider`, `LocalAudioProvider`, `KeychainStore`, `WallpaperStorageService`, `CustomFontManager`
- Produces: 完整四分頁主流程（發現 / 搜尋 / 音樂庫 / 我的與設定）、首次 4 頁引導＋免責確認門禁、全域桌布同步層、懸浮 MiniPlayer、四平台連線狀態頁（含網易雲 QR 掃碼／Cookie 匯入與遮罩狀態檢視）。

- [ ] **Step 1: 實作 `AppDependencies` 與 `PrimeDonutApp`（啟動 `SecretsBootstrap`、載入示範曲庫至 `SwiftData`、注入 `.locale` 與 `ModelContainer`）**
- [ ] **Step 2: 實作 `RootView`、`OnboardingFlowView`、`GlobalWallpaperBackground` 與 `MiniPlayerBar`**
  - `MiniPlayerBar` 放置於底部安全區 `.prismBottomBar`，並包覆在 `GlassEffectContainer` 內；按鈕使用無外框基礎 SF Symbols（`play.fill`、`pause.fill`、`forward.fill`、`music.note.list`）。
- [ ] **Step 3: 實作 `DiscoverView`、`SearchView`、`LibraryView` 與 `PlaylistDetailView`**
  - 支援平台切換膠囊（Local Demo / Apple Music / 網易雲；Spotify 與 YouTube 標記為 M2 預告狀態並顯示其憑證就緒檢查）、唯讀鏡像「複製為跨平台自訂歌單」、建立／管理跨平台混合歌單。
- [ ] **Step 4: 實作全部 `Settings` 子頁面（主題色／色盤／4 種 UI 樣式、桌布庫深淺槽位、字體匯入、四平台連線設定、四語系切換、JSON 備份與還原、使用說明與更新日誌）**
- [ ] **Step 5: 建置並執行所有測試確保零編譯錯誤與四語系無遺漏**
  - Run: `cd ~/PrimeDonut && xcodegen generate && DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer xcodebuild test -project PrimeDonut.xcodeproj -scheme PrimeDonut -destination 'platform=iOS Simulator,name=iPhone 17'`
  - Expected: BUILD & ALL TESTS SUCCEEDED。
- [ ] **Step 6: Commit**
  - Run: `git add PrimeDonut/App PrimeDonut/Features/Root PrimeDonut/Features/Discover PrimeDonut/Features/Search PrimeDonut/Features/Library PrimeDonut/Features/Settings && git commit -m "feat: build app shell, onboarding, library, search, and DIY settings UI"`

---

### Task 9: 極致 DIY 播放器、4 種進度條、底欄自由拖曳、「切換音源」面板與 3D 發光模糊歌詞

**Files:**
- Create: `PrimeDonut/Features/Player/PlayerView.swift`
- Create: `PrimeDonut/Features/Player/ProgressBarStylesView.swift`
- Create: `PrimeDonut/Features/Player/AmbiencePulseView.swift`
- Create: `PrimeDonut/Features/Player/LayoutEditorOverlay.swift`
- Create: `PrimeDonut/Features/Player/SourceSwitcherSheet.swift`
- Create: `PrimeDonut/Features/Player/QueueSheet.swift`
- Create: `PrimeDonut/Features/Player/LyricsView.swift`
- Create: `PrimeDonut/Features/Player/LyricsSettingsSheet.swift`
- Modify: `PrimeDonut/Features/Root/RootView.swift`（接通全螢幕 `PlayerView` 呈現與關閉轉場）

**Interfaces:**
- Consumes: `UnifiedPlaybackCoordinator`, `CrossPlatformMatcher`, `CoverPaletteExtractor`, `LyricsStyleConfig`, `PlayerLayoutConfig`, `ThemeConfig`, `ConfigStore`
- Produces: 完整的全螢幕極致 DIY 播放器與 3D 歌詞互動體驗，含所有 BeansMusic 級自訂參數與跨平台「切換音源」即時面板。

- [ ] **Step 1: 實作 `ProgressBarStylesView`（`流光`/`輝光`/`極光`/`波浪` Canvas 高幀率繪製）與 `AmbiencePulseView`（可調強度節奏脈衝光效）**
- [ ] **Step 2: 實作 `LyricsView` 與 `LyricsSettingsSheet`**
  - 支援逐行高亮縮放、點擊跳轉時間、雙語翻譯切換、長按多選複製（全選／複製）、跟隨封面取色 vs 保持自訂配色、漸層預設、發光強度、模糊起始距離（0–4 行）與模糊強度、`rotation3DEffect`（前後仰角 + 左右傾角）、字號／行距／對齊／偏移／垂直重心、純音樂空態。
- [ ] **Step 3: 實作 `LayoutEditorOverlay`（進度條／主控制列／指示條 XY 拖曳與縮放＋即時預覽＋一鍵重置）、`SourceSwitcherSheet` 與 `QueueSheet`**
  - `SourceSwitcherSheet` 顯示「優先使用主力音源」快速開關與各平台即時配對候選清單（平台徽章、歌名／歌手、時長、配對信心度），點選即切換並記憶 `preferredOverrideSource`。
- [ ] **Step 4: 整合 `PlayerView` 與封面飛入左上角動畫、圓形旋轉封面切換、上下滑動切歌（抖音式過渡）與左右滑動切歌，並連接至 `RootView`**
- [ ] **Step 5: 執行完整模擬器建置、全套單元測試與 iOS Simulator 啟動實機驗收**
  - Run: `cd ~/PrimeDonut && xcodegen generate && DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer xcodebuild test -project PrimeDonut.xcodeproj -scheme PrimeDonut -destination 'platform=iOS Simulator,name=iPhone 17'`
  - Verify on Simulator（啟動 App 並切換 繁中／簡中／英／日 四語系、播放示範曲驗證動態取色與 3D 歌詞）。
- [ ] **Step 6: Commit**
  - Run: `git add PrimeDonut/Features/Player PrimeDonut/Features/Root/RootView.swift && git commit -m "feat: complete DIY player, 4 progress styles, layout editor, source switcher, and 3D lyrics"`
