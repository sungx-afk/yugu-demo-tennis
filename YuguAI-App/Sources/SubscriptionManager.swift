import Foundation
import StoreKit

enum SubscriptionError: LocalizedError {
    case productUnavailable
    case userCancelled
    case pending
    case unverified

    var errorDescription: String? {
        switch self {
        case .productUnavailable: return "订阅商品暂不可用，请稍后重试"
        case .userCancelled: return "已取消购买"
        case .pending: return "购买正在等待处理，请稍后完成"
        case .unverified: return "购买凭证无法验证，请重试"
        }
    }
}

/// StoreKit 2 订阅封装：只负责商品查询、购买、恢复与交易监听，权益发放由服务端核销后决定。
@MainActor
final class SubscriptionManager: ObservableObject {
    static let shared = SubscriptionManager()
    static let productIDs = ["com.yugusoft.tennis.month", "com.yugusoft.tennis.year"]

    @Published private(set) var products: [Product] = []
    @Published private(set) var loadError: String?

    /// 收到新交易/续费/撤销时的回调，由 Account 注入以完成服务端核销。
    var onTransaction: ((Transaction) async -> Void) = { _ in }
    private var updatesTask: Task<Void, Never>?

    func loadProducts() async {
        do {
            let items = try await Product.products(for: Self.productIDs)
            products = Self.productIDs.compactMap { id in items.first { $0.id == id } }
            loadError = products.isEmpty ? "订阅商品暂不可用，请稍后重试" : nil
        } catch {
            loadError = "无法获取订阅商品：\(error.localizedDescription)"
        }
    }

    func product(_ id: String) -> Product? { products.first { $0.id == id } }

    func purchase(productID: String) async throws -> Transaction {
        guard let product = product(productID) else { throw SubscriptionError.productUnavailable }
        switch try await product.purchase() {
        case .success(let result): return try Self.verified(result)
        case .userCancelled: throw SubscriptionError.userCancelled
        case .pending: throw SubscriptionError.pending
        @unknown default: throw SubscriptionError.unverified
        }
    }

    func sync() async throws { try await AppStore.sync() }

    func currentEntitlements() async -> [Transaction] {
        var out: [Transaction] = []
        for await result in Transaction.currentEntitlements {
            guard let tx = try? Self.verified(result), Self.productIDs.contains(tx.productID) else { continue }
            out.append(tx)
        }
        return out
    }

    func startObserving() {
        guard updatesTask == nil else { return }
        updatesTask = Task { [weak self] in
            for await result in Transaction.updates {
                guard let tx = try? Self.verified(result), Self.productIDs.contains(tx.productID) else { continue }
                guard let handler = self?.onTransaction else { continue }
                await handler(tx)
            }
        }
    }

    nonisolated static func verified<T>(_ result: VerificationResult<T>) throws -> T {
        switch result {
        case .verified(let value): return value
        case .unverified: throw SubscriptionError.unverified
        }
    }
}
