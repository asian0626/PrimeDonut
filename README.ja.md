# PrimeDonut

**言語 / Language**：[繁體中文](README.md) · [简体中文](README.zh-CN.md) · [English](README.en.md) · [日本語](README.ja.md) · [한국어](README.ko.md)

ネイティブ iOS マルチエンジン音楽アプリ — **Spotify、YouTube Music、Apple Music、NetEase Cloud Music（網易雲音楽）** 4つのプラットフォームのプレイリストと再生を1つのアプリに統合。BeansMusic 風のミニマルなブラック UI と、DIY 性の高いプレイヤーが特徴です。

> **個人研究プロジェクト**（自家用）。App Store では公開していません。いずれのプラットフォームの公式クライアントでもありません。

## 特徴

- **4プラットフォーム統合**：1つのアプリで4サービスの楽曲とプレイリストを閲覧・検索・再生
- **クロスプラットフォームマッチング／音源切替**：同じ曲をプラットフォーム間で自動マッチング（ISRC + タイトル／アーティスト類似度）、再生失敗時は順にフォールバック
- **DIY プレイヤー**：テーマカラー、壁紙、レイアウト編集、プログレスバーのスタイル、カスタムフォント
- **ダイナミック歌詞**：3D チルトなどの歌詞スタイル、行単位の同期、翻訳歌詞、歌詞ソースの集約（LRCLIB など）
- **4言語 UI**：繁体字中国語、簡体字中国語、英語、日本語（String Catalog、ローカライズ網羅テスト付き）
- **ミニマルなブラック UI**：発見／検索／ライブラリ／マイ の4タブ + フローティング MiniPlayer

## 再生アーキテクチャ

再生は `UnifiedPlaybackCoordinator` が一元管理し、各プラットフォームが `PlaybackEngine` プロトコルを実装します。フォールバック順序は **Spotify → Apple Music → NetEase Cloud Music** です。

| プラットフォーム | 再生方式 |
| --- | --- |
| Spotify | 公式 SpotifyiOS SDK（App Remote）で Spotify アプリ経由のフル再生 |
| YouTube Music | WKWebView フルページ Web プレイヤー（music.youtube.com + ログイン Cookie）、広告ブロック用 userscript 内蔵 |
| Apple Music | MusicKit |
| NetEase Cloud Music | AVPlayer による直接ストリーミング |
| 最終手段 | iTunes 30秒プレビュー |

レイヤー構成：`Features`（UI）→ `Domain`（モデルとプロトコル）→ `Services`（プラットフォーム Provider、再生エンジン、歌詞、セキュリティ）→ `Persistence`（SwiftData ストアと設定）。

## 動作環境

- Xcode（プロジェクトは XcodeGen の `project.yml` から生成）、iOS 17 以降、Swift 6
- 各プラットフォームの開発者認証情報は各自で用意してください（下記参照）— 本リポジトリに**鍵は含まれていません**

## セットアップ

1. `PrimeDonut/Resources/Secrets.example.plist` を `Secrets.local.plist` にコピーし、自分の値を入力します（Spotify Client ID／Secret、YouTube Data API Key など）。`Secrets.local.plist` は `.gitignore` で除外され、コミットされません。
2. またはアプリ内の「マイ」画面から各プラットフォームにログインします（Spotify は公式アプリ認可、YouTube Music／NetEase は Web ログインの Cookie）。
3. 認証情報は実行時に端末の Keychain にのみ保存されます。

## ビルドとテスト

```text
open PrimeDonut.xcodeproj   # または XcodeGen で project.yml から再生成
# Xcode で Run（Cmd+R）して端末にインストール
# テスト：Cmd+U（58件 — 再生コーディネーション、クロスプラットフォームマッチング、ローカライズ網羅）
```

## プロジェクト構成

```text
PrimeDonut/
  App/           アプリ入口、依存関係の組み立て（AppDependencies）、ローカライズ管理
  Features/      Discover / Search / Library / Player / Profile / Settings / Auth / Root
  Domain/        Models と Protocols（PlaybackEngine、MusicPlatformProvider）
  Services/      Playback / Providers / Lyrics / Security（Keychain）
  Persistence/   SwiftData モデル、LibraryActor、ConfigStore
  Resources/     Localizable.xcstrings、Assets、Secrets テンプレート
PrimeDonutTests/ 各モジュールに対応するユニットテスト
docs/            設計ドキュメントと開発記録
```

## 注意事項

- 本プロジェクトは個人研究目的で、各プラットフォームの公開または非公式インターフェースを使用しています。利用時は各プラットフォームの利用規約を遵守してください。
- YouTube Music の Web 再生と NetEase 連携は研究的な実装であり、プラットフォーム側の仕様変更で動作しなくなる可能性があります。
- 本リポジトリはワンタイムのスナップショットアップロードです。ローカルの Git 履歴は含まれず、バイナリ資産（アプリアイコン PNG、デモ音声 WAV）はスナップショットに含まれていません。ソースコードとドキュメントは完全です。
- ライセンス：個人研究プロジェクトのため、ライセンスは付与されていません（All rights reserved）。
