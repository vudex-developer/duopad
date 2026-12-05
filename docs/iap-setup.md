# 인앱 구매 설정과 Sandbox 검증

앱 코드는 가격을 갖고 있지 않습니다. 구매 화면의 모든 가격은 App Store Connect에 설정한 값을 StoreKit으로 불러와 현지 통화로 표시합니다. 아래는 계정 소유자만 할 수 있는 설정입니다.

## App Store Connect에서 할 일

1. 번들 ID `app.duopad.ios`를 전용 App ID로 등록하고(인앱 구매 기능 포함) 앱 레코드를 만듭니다. 와일드카드 프로파일로는 인앱 구매를 시험할 수 없습니다.
2. 유료 앱 계약, 은행, 세금 정보를 완료합니다. 완료 전에는 상품이 앱에 내려오지 않습니다.
3. 인앱 구매를 만듭니다.
   - 유형: 비소모성(Non-Consumable)
   - 제품 ID: `app.duopad.ios.pro`
   - 가격: 기준 국가 미국, 19.99달러. 다른 국가는 자동 환산을 사용합니다.
   - 가격 일정: 프로모션 종료일에 29.99달러로 바뀌도록 예약합니다.
   - 표시 이름과 설명을 영어, 한국어, 일본어로 입력합니다.
   - 가족 공유 여부를 정합니다.
4. 가격 일정을 저장한 뒤, 29.99달러 단계의 국가별 가격(최소 한국, 일본)을 확인해 `Apps/iOS/Resources/Store/pricing_policy.json`의 `regularPrices`에 넣고, `launchEndsAt`에 종료 시각을 넣습니다.
5. 사용자 및 액세스 > Sandbox에서 Sandbox 테스터 계정을 만듭니다. 한국, 미국, 일본 스토어 계정을 하나씩 만들면 통화 표시까지 확인할 수 있습니다.
6. 디자인 팩을 판매하기 시작할 때: 비소모성, 제품 ID `app.duopad.ios.pack.<항목 id>` (예: `app.duopad.ios.pack.keycap.ceramic`). 만들기 전까지 출시 빌드에서는 "Coming Soon"으로 보입니다.

## 폰에서 검증할 순서

아이폰 설정 > 개발자 > Sandbox Apple 계정에 테스터로 로그인한 뒤 진행합니다.

1. 구매 화면: 설정 > Pro and Designs > See What Pro Adds. 가격이 현지 통화로 보이고 출시가 안내 문구가 종료일과 이후 가격을 말하는지 확인합니다.
2. Sandbox 결제: Buy Pro. 결제 뒤 시트가 닫히고 설정에 "Pro unlocked"가 보이는지 확인합니다.
3. 구매 복원: 앱을 삭제하고 다시 설치한 뒤 Restore Purchases.
4. Free/Pro 전환: App Store Connect의 Sandbox 테스터에서 구매 내역을 지운 뒤 앱을 다시 열면 Free로 돌아오는지 확인합니다. 직접 만든 키가 6개를 넘으면 자물쇠 표시가 됩니다.
5. 환불: Sandbox 테스터의 환불 요청으로 Pro가 해제되는지 확인합니다.
6. 스토어를 일본, 미국 계정으로 바꿔 통화와 언어가 바뀌는지 확인합니다.

App ID 등록 전에는 Xcode의 StoreKit 구성 파일로 1~3번을 시뮬레이터에서 미리 볼 수 있습니다(실제 App Store 가격은 아님).
