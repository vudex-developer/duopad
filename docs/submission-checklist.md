# 심사 제출 체크리스트

## 본인만 할 수 있는 일 (계정과 법적 동의)

- [ ] Apple Developer Program 가입 (연 99달러). 개인 가입은 보통 하루 안, 사업자 가입은 D-U-N-S 확인으로 며칠 걸릴 수 있음
- [ ] App Store Connect > 계약 > **유료 앱 계약** 동의, 은행 계좌와 세금 정보 입력. 이게 끝나야 앱 내 구입을 심사에 낼 수 있고, 처리에 시간이 걸릴 수 있음
- [ ] 번들 ID 등록: `app.duopad.ios`, `app.duopad.mac`
- [ ] App Store Connect에서 앱 만들기 (이름 중복 여부가 여기서 확인됨)
- [ ] 앱 내 구입 만들기: 비소모성, `app.duopad.ios.pro`, 가격 14.99달러, 심사용 스크린샷 첨부
- [ ] `project.yml`의 `DEVELOPMENT_TEAM`에 팀 ID 입력
- [ ] 개인정보 처리방침과 지원 페이지를 올릴 공개 주소 정하기 (`docs/privacy.md`의 연락처 채우기)

## 빌드 (맥미니)

- [ ] `fix/first-xcode-build`: 두 앱이 Xcode에서 빌드됨
- [ ] `feature/launch-prep` 병합 뒤 다시 빌드 (StoreKit, TLS, 아이콘 포함)
- [ ] 시뮬레이터에서 페어링과 키 입력 확인. **TLS-PSK 연결이 실제로 맺어지는지 반드시 확인**
- [ ] 세 가지 레이아웃 확인, 무료 상태에서 잠금과 구매 화면 확인
- [ ] StoreKit 샌드박스 계정으로 구매와 복원 확인

## Mac 컴패니언 배포 (심사 전에 내려받기 주소가 살아 있어야 함)

- [ ] Developer ID Application 인증서로 서명
- [ ] `xcrun notarytool`로 공증하고 `stapler`로 붙이기
- [ ] dmg 또는 zip을 공개 주소에 올리기
- [ ] App Store 설명과 심사 메모의 `[내려받기 주소]` 채우기

## 제출

- [ ] Archive 후 App Store Connect로 업로드
- [ ] `docs/appstore.md`의 이름, 부제, 설명, 키워드, 심사 메모 입력
- [ ] 스크린샷 올리기
- [ ] 앱 개인정보: "데이터를 수집하지 않음"
- [ ] 앱 내 구입을 이 버전에 연결하고 심사 제출

## 알고 제출하는 위험

- 듀오 실기기에서 확인하지 못한 채 제출하면 접힘 전환과 탁상 분할 방향에 문제가 남아 있을 수 있음
- 이름의 "Duo"가 상표 문제로 지적될 수 있음
- Mac 컴패니언 없이는 핵심 기능이 동작하지 않으므로 심사 메모의 데모 모드 안내가 중요함
