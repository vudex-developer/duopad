#!/usr/bin/env python3
"""Writes Apps/iOS/Resources/Localizable.xcstrings from the table below.

VU:DECK 1.0 ships in English only (Global Release Plan v1.0). By default
the catalog is written with the English keys and no translations, so the
app bundle has no Korean or Japanese. The Korean and Japanese rows are kept
here for a later release; pass --with-translations to write them.

English is the source language and the key. Add a row to add a string:
    (key, Korean, Japanese)
Keys must match the string in the Swift source exactly. An interpolated
String becomes %@ and an interpolated Int becomes %lld.

    python3 tools/l10n/build_catalog.py Apps/iOS/Resources/Localizable.xcstrings
    python3 tools/l10n/build_catalog.py --with-translations <path>
"""
import json
import sys

ROWS = [
    # Pro sheet: why it opened
    ("This widget is part of Pro", "이 위젯은 Pro에 포함되어 있습니다", "このウィジェットはProに含まれています"),
    ("More display styles come with Pro", "더 많은 디스플레이 스타일은 Pro에 포함되어 있습니다", "その他のディスプレイスタイルはProに含まれています"),
    ("The free plan includes %lld keys of your own", "무료 플랜에서는 직접 만든 키를 %lld개까지 쓸 수 있습니다", "無料プランでは自分で作ったキーを%lld個まで使えます"),
    ("More profiles come with Pro", "더 많은 프로필은 Pro에 포함되어 있습니다", "プロファイルの追加はProに含まれています"),
    ("More pages come with Pro", "더 많은 페이지는 Pro에 포함되어 있습니다", "ページの追加はProに含まれています"),
    ("Macros are part of Pro", "매크로는 Pro에 포함되어 있습니다", "マクロはProに含まれています"),
    ("This theme comes with Pro", "이 테마는 Pro에 포함되어 있습니다", "このテーマはProに含まれています"),
    ("Automatic switching is part of Pro", "자동 전환은 Pro에 포함되어 있습니다", "自動切り替えはProに含まれています"),
    ("Make it yours", "나만의 덱으로 만드세요", "自分だけのデッキに"),
    ("The built-in keys always work. Pro removes the limit on keys you set up yourself.",
     "기본 키는 언제나 쓸 수 있습니다. Pro는 직접 만든 키의 개수 제한을 없앱니다.",
     "標準のキーはいつでも使えます。Proでは自分で作るキーの数に制限がなくなります。"),
    ("Free gives you the whole deck. Pro is for making it your own.",
     "무료로도 덱 전체를 쓸 수 있습니다. Pro는 덱을 내 것으로 꾸미기 위한 것입니다.",
     "無料でもデッキ全体を使えます。Proはデッキを自分好みにするためのものです。"),
    ("You can keep looking around. Nothing you have set up changes.",
     "계속 둘러보셔도 됩니다. 지금까지 설정한 내용은 바뀌지 않습니다.",
     "このまま見て回れます。これまでの設定は何も変わりません。"),
    # Pro sheet: what Pro adds
    ("LCD widgets", "LCD 위젯", "LCDウィジェット"),
    ("Focus timer, world clock, volume and battery gauges",
     "집중 타이머, 세계 시계, 볼륨 및 배터리 게이지", "集中タイマー、世界時計、音量とバッテリーのゲージ"),
    ("Unlimited keys of your own", "직접 만든 키 무제한", "自分で作るキーが無制限"),
    ("No limit on the shortcuts you set up", "직접 설정하는 단축키에 개수 제한이 없습니다", "自分で設定するショートカットの数に制限がありません"),
    ("Profiles and pages", "프로필과 페이지", "プロファイルとページ"),
    ("Separate sets for each kind of work", "작업 종류마다 따로 구성할 수 있습니다", "作業の種類ごとに分けて構成できます"),
    ("Macros", "매크로", "マクロ"),
    ("Several steps on one key", "키 하나로 여러 단계를 실행합니다", "1つのキーで複数の手順を実行します"),
    ("Automatic switching", "자동 전환", "自動切り替え"),
    ("Follows the app in front on your Mac", "Mac에서 맨 앞에 있는 앱에 맞춰 바뀝니다", "Macで最前面にあるAppに合わせて切り替わります"),
    ("Premium designs", "프리미엄 디자인", "プレミアムデザイン"),
    ("The themes and display styles that come with Pro", "Pro에 포함된 테마와 디스플레이 스타일", "Proに含まれるテーマとディスプレイスタイル"),
    # Pro sheet: buying
    ("Pro is unlocked", "Pro를 사용 중입니다", "Proを利用中です"),
    ("Buy Pro %@", "Pro 구매 %@", "Proを購入 %@"),
    ("Buy Pro", "Pro 구매", "Proを購入"),
    ("The price is loading from the App Store.", "App Store에서 가격을 불러오는 중입니다.", "App Storeから価格を読み込んでいます。"),
    ("Restore Purchases", "구매 복원", "購入を復元"),
    ("Buy once and keep it. This is not a subscription. Design packs in the Design Store are sold separately.",
     "한 번 구매하면 계속 쓸 수 있습니다. 구독이 아닙니다. Design Store의 디자인 팩은 별도로 판매합니다.",
     "一度の購入でずっと使えます。サブスクリプションではありません。Design Storeのデザインパックは別売りです。"),
    ("Not Now", "나중에", "今はしない"),
    ("Launch price until %@. From then on the price is %@.",
     "%@까지 출시 기념 가격입니다. 그 이후 가격은 %@입니다.", "%@まで発売記念価格です。それ以降の価格は%@です。"),
    ("Launch price. After the launch period the price is %@.",
     "출시 기념 가격입니다. 출시 기간이 끝나면 가격은 %@입니다.", "発売記念価格です。発売記念期間の終了後の価格は%@です。"),
    ("Launch price until %@. The price goes up after that.",
     "%@까지 출시 기념 가격입니다. 그 이후에는 가격이 오릅니다.", "%@まで発売記念価格です。それ以降は価格が上がります。"),
    ("Purchase details could not be loaded. Try again in a moment.",
     "구매 정보를 불러오지 못했습니다. 잠시 후 다시 시도해 주세요.", "購入情報を読み込めませんでした。しばらくしてからもう一度お試しください。"),
    ("The purchase could not be verified.", "구매를 확인하지 못했습니다.", "購入を確認できませんでした。"),
    ("Waiting for approval. It unlocks by itself once approved.",
     "승인을 기다리고 있습니다. 승인되면 자동으로 잠금이 풀립니다.", "承認を待っています。承認されると自動的に利用できるようになります。"),
    ("The purchase did not go through. %@", "구매가 완료되지 않았습니다. %@", "購入を完了できませんでした。%@"),
    ("Your purchases are back.", "구매 항목을 복원했습니다.", "購入を復元しました。"),
    ("The App Store could not be reached. Try again in a moment.",
     "App Store에 연결하지 못했습니다. 잠시 후 다시 시도해 주세요.", "App Storeに接続できませんでした。しばらくしてからもう一度お試しください。"),
    ("There is nothing to restore.", "복원할 구매 항목이 없습니다.", "復元できる購入はありません。"),
    ("Your purchases are already here.", "구매 항목이 이미 적용되어 있습니다.", "購入はすでに反映されています。"),
    # Design Store
    ("Design Store", "Design Store", "Design Store"),
    ("Collect your favorites.", "마음에 드는 디자인을 모아 보세요.", "お気に入りを集めましょう。"),
    ("A new look never changes your keys or your widgets.",
     "디자인을 바꿔도 키와 위젯 설정은 그대로입니다.", "デザインを変えても、キーとウィジェットの設定はそのままです。"),
    ("Designs with a price are sold one by one and are yours to keep. Pro is a separate licence: buying a design does not unlock Pro features, and Pro covers only the designs marked as coming with Pro.",
     "가격이 표시된 디자인은 하나씩 판매하며 구매하면 계속 소유합니다. Pro는 별도의 라이선스입니다. 디자인을 구매해도 Pro 기능이 열리지 않으며, Pro에는 'Pro에 포함'이라고 표시된 디자인만 들어 있습니다.",
     "価格が表示されているデザインは1つずつ販売され、購入後はずっと使えます。Proは別のライセンスです。デザインを購入してもProの機能は使えず、Proに含まれるのは「Proに含まれています」と表示されたデザインだけです。"),
    ("Your keys, pages and widgets stay exactly as they are. A design does not unlock Pro features.",
     "키, 페이지, 위젯은 그대로 유지됩니다. 디자인을 구매해도 Pro 기능이 열리지는 않습니다.",
     "キー、ページ、ウィジェットはそのままです。デザインを購入してもProの機能は使えません。"),
    ("In use", "사용 중", "使用中"),
    ("Included", "기본 포함", "標準で付属"),
    ("Included with Pro", "Pro에 포함", "Proに含まれています"),
    ("Comes with Pro", "Pro에 포함", "Proに含まれています"),
    ("Owned", "보유 중", "購入済み"),
    ("Coming Soon", "출시 예정", "近日公開"),
    ("Use This Design", "이 디자인 사용", "このデザインを使う"),
    ("Buy %@", "구매 %@", "購入 %@"),
    ("Close", "닫기", "閉じる"),
    ("Themes", "테마", "テーマ"),
    ("Keycaps", "키캡", "キーキャップ"),
    ("Displays", "디스플레이", "ディスプレイ"),
    ("Dials", "다이얼", "ダイヤル"),
    ("Sounds", "사운드", "サウンド"),
    ("Creator Presets", "크리에이터 프리셋", "クリエイタープリセット"),
    # Pairing
    ("Open VU:DECK Companion on your Mac and scan the QR code under Pair in its menu bar icon. Both devices must be on the same Wi-Fi network.",
     "Mac에서 VU:DECK Companion을 열고 메뉴 막대 아이콘의 Pair에 있는 QR 코드를 스캔하세요. 두 기기가 같은 Wi-Fi 네트워크에 있어야 합니다.",
     "MacでVU:DECK Companionを開き、メニューバーアイコンのPairにあるQRコードをスキャンしてください。両方のデバイスが同じWi-Fiネットワークに接続されている必要があります。"),
    ("Scan QR Code", "QR 코드 스캔", "QRコードをスキャン"),
    ("Or paste a pairing link", "또는 페어링 링크 붙여넣기", "またはペアリングリンクを貼り付け"),
    ("Connect", "연결", "接続"),
    ("Try It Without a Mac", "Mac 없이 둘러보기", "Macなしで試す"),
    ("That is not a VU:DECK pairing code.", "VU:DECK 페어링 코드가 아닙니다.", "VU:DECKのペアリングコードではありません。"),
    # Settings
    ("Pocket (cover)", "포켓(커버)", "ポケット(カバー)"),
    ("Desk", "데스크", "デスク"),
    ("Full deck", "풀 덱", "フルデッキ"),
    ("Automatic follows how the device is folded and the screen size. On a device that does not fold, pick the layout you want.",
     "자동은 기기를 접은 상태와 화면 크기를 따릅니다. 접히지 않는 기기에서는 원하는 레이아웃을 고르세요.",
     "自動では、デバイスの折りたたみ状態と画面サイズに合わせます。折りたためないデバイスでは、使いたいレイアウトを選んでください。"),
    ("Settings", "설정", "設定"),
    ("Done", "완료", "完了"),
    ("Back", "뒤로", "戻る"),
    ("Theme", "테마", "テーマ"),
    ("Sound & Haptics", "사운드 및 햅틱", "サウンドと触覚"),
    ("Key sounds", "키 사운드", "キーの音"),
    ("Volume", "음량", "音量"),
    ("Haptics", "햅틱", "触覚フィードバック"),
    ("Coming soon", "출시 예정", "近日公開"),
    ("Connection", "연결", "接続"),
    ("Unpair", "연결 해제", "ペアリングを解除"),
    ("Leave Demo", "데모 종료", "デモを終了"),
    ("Layout", "레이아웃", "レイアウト"),
    ("Automatic", "자동", "自動"),
    ("Pro and Designs", "Pro 및 디자인", "Proとデザイン"),
    ("Pro unlocked", "Pro 사용 중", "Pro利用中"),
    ("See What Pro Adds", "Pro 기능 보기", "Proの機能を見る"),
]


def unit(value):
    return {"stringUnit": {"state": "translated", "value": value}}


def main(path, translations=False):
    strings = {}
    for key, ko, ja in ROWS:
        assert key not in strings, key
        for text in (ko, ja):
            assert text.count("%@") == key.count("%@") and text.count("%lld") == key.count("%lld"), key
        strings[key] = {"localizations": {"ko": unit(ko), "ja": unit(ja)}} if translations else {}
    catalog = {"sourceLanguage": "en", "strings": dict(sorted(strings.items())), "version": "1.0"}
    with open(path, "w", encoding="utf-8") as out:
        json.dump(catalog, out, ensure_ascii=False, indent=2)
        out.write("\n")
    print(f"{len(strings)} strings -> {path}")


if __name__ == "__main__":
    args = [a for a in sys.argv[1:] if a != "--with-translations"]
    main(args[0], translations="--with-translations" in sys.argv[1:])
