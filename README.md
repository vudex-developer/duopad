# DuoPad

아이폰 듀오를 Mac용 버튼패드로 쓰는 앱입니다. 접으면 커버 화면에 자주 쓰는 키, 반쯤 접어 세우면 위쪽에 Mac 상태 타일과 아래쪽에 키, 펼치면 내부 화면 전체가 패드가 됩니다. 일반 아이폰과 아이패드에서도 동작합니다.

## 구성

| 경로 | 내용 |
| --- | --- |
| `Packages/DuoPadKit` | 공용 로직. 통신 규격, 덱 모델, 자세 판정, 페어링, 요금제 제한. Foundation만 사용 |
| `Apps/iOS` | 아이폰 앱 (SwiftUI, iOS 18 이상, 힌지 기능은 iOS 27.1 이상) |
| `Apps/Mac` | Mac 컴패니언 메뉴 막대 앱 (macOS 15 이상) |
| `project.yml` | XcodeGen 프로젝트 정의 |

## 빌드

Xcode 27.1 이상이 필요합니다 (힌지 API가 iOS 27.1 SDK에 있음).

```sh
brew install xcodegen
xcodegen            # DuoPad.xcodeproj 생성
open DuoPad.xcodeproj
```

1. `DuoPadMac` 스킴을 실행하면 메뉴 막대에 아이콘이 생깁니다. `페어링…`을 엽니다.
2. `DuoPad` 스킴을 iPhone Duo 시뮬레이터나 실기기에서 실행합니다.
3. 실기기는 QR을 스캔하고, 시뮬레이터는 Mac에서 `페어링 링크 복사` 후 앱에 붙여넣습니다.
4. 단축키 키가 동작하려면 Mac에서 손쉬운 사용 권한을 허용합니다.

공용 로직 테스트는 `cd Packages/DuoPadKit && swift test` 입니다.

## 동작 방식

- 폰과 Mac은 같은 Wi-Fi에서 Bonjour(`_duopad._tcp`)로 찾고 WebSocket으로 JSON 메시지를 주고받습니다. 서버를 거치지 않습니다.
- QR에 32바이트 비밀 값이 들어 있고, 이 값은 네트워크로 전송되지 않습니다. 연결할 때마다 양쪽이 HMAC-SHA256으로 서로를 확인합니다.
- 폰은 키 ID만 보냅니다. 단축키와 실행할 앱 같은 실제 동작은 Mac의 `~/Library/Application Support/DuoPad/deck.json`에만 있습니다.
- 레이아웃은 앱이 받은 화면 크기로 정하고, 힌지 상태는 탁상과 펼침을 가르는 데만 씁니다.

## 검증 상태

- `DuoPadKit`: Linux에서 24개 테스트 통과.
- iOS 앱과 Mac 앱: 문법 검사만 통과했고 Xcode에서 빌드한 적이 없습니다. 첫 빌드에서 컴파일 오류가 나올 수 있습니다.
- 힌지 API(`onHingeChange`, `ArrangementView`) 사용법은 공개 글을 따라 작성했고 실기기에서 확인하지 못했습니다. 특히 탁상 자세에서 어느 쪽이 위 절반에 놓이는지 확인이 필요합니다.

## 출시 전 남은 일

- [ ] Xcode에서 빌드하고 컴파일 오류 수정
- [ ] 듀오 실기기 확인: 접는 순간 커버 화면으로 이어지는지, 탁상 분할 방향, 화면 켜 둘 때 배터리
- [ ] 통신 암호화(TLS-PSK). 지금은 인증만 하고 내용은 평문입니다. 키 ID와 곡 제목이 같은 Wi-Fi에서 보일 수 있습니다
- [ ] StoreKit 2로 Pro 일회성 구매 붙이기 (`PlanLimits`에 제한 규칙은 이미 있음)
- [ ] 앱 아이콘, 스크린샷, App Store 설명, 개인정보 처리방침 페이지
- [ ] Mac 컴패니언 Developer ID 서명과 공증, 내려받기 페이지, 자동 업데이트(Sparkle)
- [ ] 심사 메모: 데모 모드(`Mac 없이 둘러보기`) 안내와 로컬 네트워크 권한 사유
- [ ] TestFlight 배포
