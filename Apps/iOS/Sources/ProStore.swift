import StoreKit
import SwiftUI

/// One-time Pro unlock (non-consumable) with StoreKit 2.
@MainActor
final class ProStore: ObservableObject {
    static let productID = "app.duopad.ios.pro"

    @Published private(set) var isPro = false
    @Published private(set) var product: Product?
    @Published private(set) var isBusy = false
    @Published var message: String?

    private var updates: Task<Void, Never>?

    init() {
        updates = Task { [weak self] in
            for await result in Transaction.updates {
                if case .verified(let transaction) = result { await transaction.finish() }
                await self?.refresh()
            }
        }
        Task { await load() }
    }

    deinit { updates?.cancel() }

    func load() async {
        if product == nil {
            product = try? await Product.products(for: [Self.productID]).first
        }
        await refresh()
    }

    func refresh() async {
        var owned = false
        for await result in Transaction.currentEntitlements {
            if case .verified(let transaction) = result,
               transaction.productID == Self.productID, transaction.revocationDate == nil {
                owned = true
            }
        }
        isPro = owned
    }

    func buy() async {
        guard let product else {
            message = "지금은 구매 정보를 불러올 수 없습니다. 잠시 뒤 다시 시도해 주세요."
            await load()
            return
        }
        isBusy = true
        defer { isBusy = false }
        do {
            switch try await product.purchase() {
            case .success(let verification):
                if case .verified(let transaction) = verification {
                    await transaction.finish()
                    await refresh()
                } else {
                    message = "구매를 확인하지 못했습니다."
                }
            case .pending:
                message = "승인을 기다리는 중입니다. 승인되면 자동으로 열립니다."
            case .userCancelled:
                break
            @unknown default:
                break
            }
        } catch {
            message = "구매하지 못했습니다. \(error.localizedDescription)"
        }
    }

    func restore() async {
        isBusy = true
        defer { isBusy = false }
        do {
            try await AppStore.sync()
        } catch {
            message = "복원하지 못했습니다. \(error.localizedDescription)"
        }
        await refresh()
        if !isPro, message == nil { message = "복원할 구매 내역이 없습니다." }
    }
}

struct ProSheet: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ProSheetContent(store: model.store) { dismiss() }
    }
}

private struct ProSheetContent: View {
    @ObservedObject var store: ProStore
    let close: () -> Void

    private let features: [(String, String, String)] = [
        ("rectangle.split.1x2.fill", "탁상 레이아웃", "반쯤 접어 세우면 위에는 Mac 상태, 아래에는 키"),
        ("square.grid.3x3.fill", "펼침 레이아웃", "내부 화면 전체에 키 20개, 조그 다이얼, 페이더"),
        ("gauge.with.dots.needle.67percent", "상태 화면", "시계, 현재 앱, 재생 중인 곡, 타이머"),
        ("square.stack.3d.up.fill", "모든 키와 페이지", "키와 페이지 수 제한 없음"),
    ]

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    Text("한 번 구매로 계속 사용합니다. 구독이 아닙니다.")
                        .font(.callout)
                        .foregroundStyle(.secondary)

                    ForEach(features, id: \.1) { symbol, title, detail in
                        HStack(alignment: .top, spacing: 14) {
                            Image(systemName: symbol).font(.title3).frame(width: 30)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(title).font(.headline)
                                Text(detail).font(.subheadline).foregroundStyle(.secondary)
                            }
                        }
                    }

                    if store.isPro {
                        Label("Pro 사용 중입니다", systemImage: "checkmark.seal.fill")
                            .font(.headline)
                            .foregroundStyle(.green)
                    } else {
                        Button {
                            Task { await store.buy() }
                        } label: {
                            Text(store.product.map { "Pro 구매 \($0.displayPrice)" } ?? "Pro 구매")
                                .font(.headline)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 12)
                        }
                        .buttonStyle(.borderedProminent)
                        .disabled(store.isBusy)

                        Button("구매 복원") { Task { await store.restore() } }
                            .frame(maxWidth: .infinity)
                            .disabled(store.isBusy)
                    }

                    if let message = store.message {
                        Text(message).font(.footnote).foregroundStyle(.secondary)
                    }
                }
                .padding(24)
            }
            .navigationTitle("DuoPad Pro")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("닫기", action: close) }
            }
            .task { await store.load() }
            .onChange(of: store.isPro) { _, owned in
                if owned { close() }
            }
        }
    }
}
