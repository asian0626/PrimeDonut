# PrimeDonut

**语言 / Language**：[繁體中文](README.md) · [简体中文](README.zh-CN.md) · [English](README.en.md) · [日本語](README.ja.md) · [한국어](README.ko.md)

原生 iOS 多引擎音乐 App — 把 **Spotify、YouTube Music、Apple Music、网易云音乐** 四个平台的歌单与播放整合在同一个 App 里，灵感来自 BeansMusic 的极简黑色风格与高度 DIY 的播放器界面。

> **个人研究项目**，自用性质，不上架 App Store。非任何平台的官方客户端。

## 功能特色

- **四平台整合**：在单个 App 内浏览、搜索与播放四个平台的歌曲与歌单
- **跨平台匹配／切换音源**：同一首歌可在平台间自动匹配（ISRC + 标题／艺人相似度），播放失败时依次备用
- **极致 DIY 播放器**：主题配色、壁纸、版面编辑、进度条样式、自定义字体
- **动态歌词**：3D 倾斜等歌词样式、逐行同步、翻译歌词、歌词来源聚合（LRCLIB 等）
- **四语系界面**：繁体中文、简体中文、英文、日文（String Catalog，含完整覆盖率测试）
- **极简黑色 UI**：发现／搜索／媒体库／我 四个分页 + 浮动 MiniPlayer

## 播放架构

播放由 `UnifiedPlaybackCoordinator` 统一调度，每个平台实现 `PlaybackEngine` 协议，备用顺序为 **Spotify → Apple Music → 网易云音乐**：

| 平台 | 播放方式 |
| --- | --- |
| Spotify | 官方 SpotifyiOS SDK（App Remote），通过 Spotify App 播放完整歌曲 |
| YouTube Music | WKWebView 全页网页播放器（music.youtube.com + 登录 cookie），内置去广告 userscript |
| Apple Music | MusicKit |
| 网易云音乐 | AVPlayer 直连串流 |
| 兜底 | iTunes 30 秒预览 |

分层结构：`Features`（UI）→ `Domain`（模型与协议）→ `Services`（平台 Provider、播放引擎、歌词、安全）→ `Persistence`（SwiftData 数据库与设置）。

## 环境需求

- Xcode（项目以 XcodeGen 的 `project.yml` 生成），iOS 17+ 部署目标，Swift 6
- 你自己的各平台开发者凭证（见下方设置）— 本 repo **不含任何密钥**

## 设置

1. 把 `PrimeDonut/Resources/Secrets.example.plist` 复制为 `Secrets.local.plist`，填入你自己的值（Spotify Client ID／Secret、YouTube Data API Key 等）。`Secrets.local.plist` 已被 `.gitignore` 排除，不会进版本控制。
2. 或在 App 内「我」的页面逐一登录各平台（Spotify 走官方 App 授权、YouTube Music／网易云走 Web 登录取得 cookie）。
3. 所有凭证在运行时只存放在设备 Keychain。

## 构建与测试

```text
open PrimeDonut.xcodeproj   # 或以 XcodeGen 依 project.yml 重新生成
# Xcode 内 Run（Cmd+R）安装到设备
# 测试：Cmd+U（58 个测试，含播放调度、跨平台匹配、本地化覆盖率）
```

## 项目结构

```text
PrimeDonut/
  App/           App 入口、依赖组装（AppDependencies）、本地化管理
  Features/      Discover / Search / Library / Player / Profile / Settings / Auth / Root
  Domain/        Models 与 Protocols（PlaybackEngine、MusicPlatformProvider）
  Services/      Playback / Providers / Lyrics / Security（Keychain）
  Persistence/   SwiftData 模型、LibraryActor、ConfigStore
  Resources/     Localizable.xcstrings、Assets、Secrets 示例
PrimeDonutTests/ 对应各模块的单元测试
docs/            设计文档与开发记录
```

## 注意事项

- 本项目为个人研究用途，使用各平台的公开或非官方接口；使用时请自行遵守各平台的服务条款。
- YouTube Music 网页播放与网易云接口属于研究性实现，平台改版可能使其失效。
- 本 repo 为一次性快照上传：不含本机 Git 历史；二进制资源（App 图标 PNG、示范音频 WAV）未包含在快照内，其余源代码与文档完整。
- 授权：个人研究项目，未指定授权条款（保留所有权利）。
