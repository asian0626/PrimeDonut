# PrimeDonut

**언어 / Language**: [繁體中文](README.md) · [简体中文](README.zh-CN.md) · [English](README.en.md) · [日本語](README.ja.md) · [한국어](README.ko.md)

네이티브 iOS 멀티 엔진 음악 앱 — **Spotify, YouTube Music, Apple Music, NetEase Cloud Music(왕이윈 음악)** 네 플랫폼의 플레이리스트와 재생을 하나의 앱에 통합했습니다. BeansMusic 스타일의 미니멀한 블랙 UI와 높은 DIY 커스터마이징이 특징입니다.

> **개인 연구 프로젝트**(자가용). App Store에 출시하지 않습니다. 어떤 플랫폼의 공식 클라이언트도 아닙니다.

## 주요 기능

- **네 플랫폼 통합**: 하나의 앱에서 네 서비스의 곡과 플레이리스트를 탐색, 검색, 재생
- **크로스 플랫폼 매칭 / 음원 전환**: 같은 곡을 플랫폼 간에 자동 매칭(ISRC + 제목/아티스트 유사도), 재생 실패 시 순서대로 폴백
- **DIY 플레이어**: 테마 색상, 배경화면, 레이아웃 편집, 진행 바 스타일, 사용자 지정 글꼴
- **다이내믹 가사**: 3D 틸트 등 가사 스타일, 줄 단위 동기화, 번역 가사, 가사 소스 통합(LRCLIB 등)
- **4개 언어 UI**: 번체 중국어, 간체 중국어, 영어, 일본어(String Catalog, 현지화 커버리지 테스트 포함)
- **미니멀 블랙 UI**: 발견 / 검색 / 라이브러리 / 나 4개 탭 + 플로팅 MiniPlayer

## 재생 아키텍처

재생은 `UnifiedPlaybackCoordinator`가 통합 관리하고, 각 플랫폼은 `PlaybackEngine` 프로토콜을 구현합니다. 폴백 순서는 **Spotify → Apple Music → NetEase Cloud Music** 입니다.

| 플랫폼 | 재생 방식 |
| --- | --- |
| Spotify | 공식 SpotifyiOS SDK(App Remote)로 Spotify 앱을 통한 전체 곡 재생 |
| YouTube Music | WKWebView 전체 페이지 웹 플레이어(music.youtube.com + 로그인 쿠키), 광고 차단 userscript 내장 |
| Apple Music | MusicKit |
| NetEase Cloud Music | AVPlayer 직접 스트리밍 |
| 최후 수단 | iTunes 30초 미리듣기 |

계층 구조: `Features`(UI) → `Domain`(모델과 프로토콜) → `Services`(플랫폼 Provider, 재생 엔진, 가사, 보안) → `Persistence`(SwiftData 저장소와 설정).

## 요구 사항

- Xcode(프로젝트는 XcodeGen의 `project.yml`로 생성), iOS 17 이상, Swift 6
- 각 플랫폼의 개발자 자격 증명은 직접 준비해야 합니다(아래 설정 참조) — 이 저장소에는 **키가 포함되어 있지 않습니다**

## 설정

1. `PrimeDonut/Resources/Secrets.example.plist`를 `Secrets.local.plist`로 복사하고 자신의 값을 입력합니다(Spotify Client ID/Secret, YouTube Data API Key 등). `Secrets.local.plist`는 `.gitignore`로 제외되어 커밋되지 않습니다.
2. 또는 앱 안의 '나' 화면에서 각 플랫폼에 로그인합니다(Spotify는 공식 앱 인증, YouTube Music/NetEase는 웹 로그인 쿠키).
3. 모든 자격 증명은 실행 시 기기의 Keychain에만 저장됩니다.

## 빌드 및 테스트

```text
open PrimeDonut.xcodeproj   # 또는 XcodeGen으로 project.yml에서 다시 생성
# Xcode에서 Run(Cmd+R)으로 기기에 설치
# 테스트: Cmd+U (58개 — 재생 조율, 크로스 플랫폼 매칭, 현지화 커버리지)
```

## 프로젝트 구조

```text
PrimeDonut/
  App/           앱 진입점, 의존성 조립(AppDependencies), 현지화 관리
  Features/      Discover / Search / Library / Player / Profile / Settings / Auth / Root
  Domain/        Models와 Protocols(PlaybackEngine, MusicPlatformProvider)
  Services/      Playback / Providers / Lyrics / Security(Keychain)
  Persistence/   SwiftData 모델, LibraryActor, ConfigStore
  Resources/     Localizable.xcstrings, Assets, Secrets 템플릿
PrimeDonutTests/ 각 모듈에 대응하는 단위 테스트
docs/            설계 문서와 개발 기록
```

## 참고 사항

- 이 프로젝트는 개인 연구 목적으로 각 플랫폼의 공개 또는 비공식 인터페이스를 사용합니다. 사용 시 각 플랫폼의 서비스 약관을 준수하세요.
- YouTube Music 웹 재생과 NetEase 연동은 연구용 구현으로, 플랫폼 변경 시 동작하지 않을 수 있습니다.
- 이 저장소는 일회성 스냅샷 업로드입니다. 로컬 Git 기록은 포함되지 않으며, 바이너리 자산(앱 아이콘 PNG, 데모 오디오 WAV)은 스냅샷에 포함되어 있지 않습니다. 소스 코드와 문서는 완전합니다.
- 라이선스: 개인 연구 프로젝트로, 라이선스를 부여하지 않습니다(All rights reserved).
