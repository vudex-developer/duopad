# VU:DECK Pro 로컬 결제 테스트 (App Store Connect 없이)

법인 전환 승인 전에는 App Store Connect에 상품을 만들 수 없으므로, Xcode의 StoreKit Test로 결제를 흉내 냅니다. 실제 결제는 일어나지 않습니다.

- 설정 파일: `Apps/iOS/DuoPad.storekit` (Pro `app.duopad.ios.pro`, 비소모성, 19.99달러, 스토어프런트 USA)
- 스킴: `DuoPad` 스킴의 Run에 이 파일이 연결되어 있음 (`project.yml`의 `storeKitConfiguration`). Xcode에서 실행할 때만 쓰이고, 아카이브와 TestFlight에는 들어가지 않음.
- 출시가 문구 정보: `Apps/iOS/Resources/Store/pricing_policy.json` (미국 출시가 19.99, 정가 29.99, 출시일부터 30일)

## 1. 자동 테스트 (시뮬레이터 또는 연결된 폰)

```sh
xcodegen
xcodebuild test -scheme DuoPad -destination 'platform=iOS Simulator,name=<기기 이름>' -only-testing:DuoPadStoreTests
```

주의: `CODE_SIGNING_ALLOWED=NO`를 붙이면 StoreKit 설정 파일이 테스트에 연결되지 않아 8개가 "Pro did not load from DuoPad.storekit"로 실패하고 구매 복원 테스트가 멈춥니다. 이 테스트는 서명 옵션을 빼고 실행합니다(시뮬레이터는 기본 임시 서명으로 충분). 맥미니 첫 실행(bda1f50, iPhone Duo 시뮬레이터): 10개 모두 통과.

앱을 Xcode 스킴 없이(예: `simctl launch`) 실행하면 로컬 설정 파일 대신 Apple의 Sandbox 스토어에 연결되므로, 시뮬레이터에 Apple 계정이 없을 때 시스템 로그인 창이 한 번 뜰 수 있습니다. 앱 코드에서 로그인을 요청하는 호출(`AppStore.sync`)은 Restore Purchases 버튼에만 있습니다.

`Apps/iOS/Tests/StoreKitLocalTests.swift`가 확인하는 것:

| 테스트 | 확인 내용 |
| --- | --- |
| testProLoadsWithTheLaunchPriceAsANonConsumable | Pro가 비소모성, 19.99, 구독 아님 |
| testBuyingUnlocksProForGood | 구매 후 Pro, 새로 실행해도 StoreKit 검증 목록에서 다시 Pro |
| testRestoreBringsBackAnEarlierPurchase | 다른 기기나 재설치 전 구매를 구매 복원으로 되찾음 |
| testRefundTakesProAway | 환불되면 Pro가 꺼짐 |
| testNoTransactionsMeansFree | 구매 기록이 없으면 Free |
| testFailedPurchaseLeavesFreeAndSaysSo | 결제 실패 시 Free 유지, 안내 문구 |
| testAskToBuyWaitsThenUnlocks | 승인 대기 후 승인되면 자동으로 Pro |
| testProAndPacksAreOwnedApart | 디자인 팩을 사도 Pro가 열리지 않음 |
| testLaunchNoteShowsInTheUSAtTheLaunchPrice | 미국 19.99일 때 "정가 29.99" 문구 |
| testOtherStorefrontsShowOnlyTheirOwnPrice | 한국 스토어프런트는 원화 가격만, 출시가 문구 없음 |

## 2. 폰에서 손으로 확인

Xcode에서 `DuoPad` 스킴으로 폰에 실행합니다(Debug 빌드). 시작 전에 설정 화면의 개발용 Plan preview를 **Actual**로 두고, 테스트 구매 기록은 Forget으로 지웁니다. Xcode 메뉴 Debug > StoreKit > Manage Transactions에서 거래를 보고 지울 수 있습니다.

1. **구매 화면**: 설정 > See What Pro Adds. 목록이 Premium themes, LCD widgets, Unlimited keys 세 줄인지, 버튼이 "Buy Pro $19.99"인지, 그 아래 "Launch price. After the launch period the price is $29.99."가 보이는지. 취소선이나 "was" 표현이 없어야 함.
2. **결제**: Buy Pro 누르고 StoreKit 테스트 결제 창에서 확인. 시트가 닫히고 Pro 테마와 위젯이 바로 열리는지.
3. **영구 라이선스**: 앱을 완전히 종료 후 다시 실행. 비행기 모드로도 실행. 두 경우 모두 Pro 유지.
4. **구매 복원**: Manage Transactions에서 거래는 그대로 둔 채 앱을 지우고 다시 설치, 설정 > Restore Purchases. Pro가 돌아오는지. (로컬 테스트 환경 특성상 재설치 동작이 실제와 다를 수 있으니 최종 확인은 Sandbox에서.)
5. **환불**: Manage Transactions에서 Pro 거래를 Refund. 앱으로 돌아오면 Free로 바뀌는지.
6. **Free/Pro 전환**: Free 상태에서 Pro 테마 선택 시 Pro 안내가 뜨고, 직접 만든 키 7번째에서 제한 안내가 뜨는지. Pro 상태에서는 둘 다 막히지 않는지.
7. **출시 기간 종료 흉내**: `DuoPad.storekit`에서 Pro 가격을 29.99로 바꾸고 다시 실행. 버튼은 $29.99, 출시가 문구는 사라져야 함 (앱 업데이트 없이 문구가 빠지는 경로).
8. **다른 나라**: `DuoPad.storekit` 설정의 스토어프런트를 Korea 또는 Japan으로 바꾸고 다시 실행. 현지 통화 가격만 보이고 출시가 문구는 없어야 함 (한국, 일본 금액이 아직 정책 파일에 없어서 확인할 수 없기 때문).

끝나면 `DuoPad.storekit`의 가격과 스토어프런트를 19.99, USA로 되돌립니다.

## 3. 법인 전환 승인 뒤 (Sandbox)

`docs/iap-setup.md` 순서대로 App Store Connect에 상품을 만든 뒤, 같은 2번 항목을 Sandbox 계정으로 다시 확인합니다. 상품 ID가 `com.vudex.vudeck.pro.lifetime`로 확정되면 `ProStore.productID`와 `DuoPad.storekit`을 함께 바꿉니다.
