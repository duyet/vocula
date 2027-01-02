import Observation
import StoreKit
import SwiftUI

/// The purchases that lift the daily limit on new clips.
@MainActor @Observable
final class Unlock {
    static let lifetime = "net.duyet.vocula.lifetime"
    static let weekly = "net.duyet.vocula.weekly"
    private static let offeredKey = "unlockOffered"

    /// Lifetime first.
    private(set) var products: [Product] = []
    /// What the person has bought and not lost since; nil until the App Store has said.
    var owned: Set<String>? { purchases.ids }
    private(set) var left = FreeClips().left()
    private(set) var busy = false
    private(set) var loading = false
    private(set) var message: String?
    private var purchases = Owned()
    /// Remembered, so that going offline does not lift the limit.
    private var offered = UserDefaults.standard.bool(forKey: Unlock.offeredKey)

    init() {
        Task { [weak self] in
            // Purchases made on another device, approved by a parent, renewed or refunded.
            for await update in Transaction.updates {
                if case .verified(let transaction) = update {
                    if transaction.revocationDate != nil {
                        self?.change { $0.refund(transaction.productID) }
                    } else if !transaction.isUpgraded, transaction.expirationDate.map({ $0 > Date() }) ?? true {
                        self?.change { $0.buy(transaction.productID) }
                    }
                    await transaction.finish()
                }
                await self?.refresh()
            }
        }
        Task { [weak self] in
            // The end of a weekly plan is news of its status, not a transaction.
            for await _ in Product.SubscriptionInfo.Status.updates { await self?.refresh() }
        }
        Task { [weak self] in
            for await _ in NotificationCenter.default.notifications(named: .NSCalendarDayChanged) {
                self?.left = FreeClips().left()
            }
        }
        Task {
            await refresh()
            await load()
        }
    }

    var unlocked: Bool { owned?.isEmpty == false }
    /// There is no limit before the App Store has something to lift it, or while it has not said what is owned.
    var limited: Bool { offered && owned?.isEmpty == true }

    func allowsClip() -> Bool {
        left = FreeClips().left()  // It may be a new day.
        return !limited || left > 0
    }

    func spend() {
        FreeClips().spend()
        left = FreeClips().left()
    }

    func refresh() async {
        let question = purchases.ask()
        var found: Set<String> = []
        for await entitlement in Transaction.currentEntitlements {
            if case .verified(let transaction) = entitlement { found.insert(transaction.productID) }
        }
        change { $0.answer(found, to: question) }
        left = FreeClips().left()
    }

    /// What was said about a purchase, such as that it waits for approval, is over once something new is owned.
    private func change(_ edit: (inout Owned) -> Void) {
        let before = owned ?? []
        edit(&purchases)
        if owned?.isSubset(of: before) == false { message = nil }
    }

    /// What can be bought. Asked again each time the app comes to the front, until the App Store answers.
    func load() async {
        guard products.isEmpty, !loading else { return }
        loading = true
        defer { loading = false }
        // Without an answer, what was offered last time still holds.
        guard let found = try? await Product.products(for: [Self.lifetime, Self.weekly]) else { return }
        products = found.sorted { $0.id == Self.lifetime && $1.id != Self.lifetime }
        offered = !found.isEmpty
        UserDefaults.standard.set(offered, forKey: Self.offeredKey)
    }

    func buy(_ product: Product, with purchase: PurchaseAction) async {
        await work {
            await refresh()  // Perhaps bought on another device meanwhile.
            if owned?.contains(Self.lifetime) == true || owned?.contains(product.id) == true { return }
            switch try await purchase(product, options: []) {
            case .success(.verified(let transaction)):
                change { $0.buy(transaction.productID) }
                await transaction.finish()
            case .success(.unverified):
                message = "The App Store could not confirm this purchase, so it is not unlocked. Try again later, or ask Apple for a refund at reportaproblem.apple.com."
            case .pending:
                message = "Waiting for approval. Your clips unlock as soon as it is given."
            case .userCancelled:
                break
            @unknown default:
                break
            }
        }
    }

    func restore() async {
        await work {
            try await AppStore.sync()
            await refresh()
            if !unlocked { message = "No purchase was found for this Apple Account." }
        }
    }

    private func work(_ work: () async throws -> Void) async {
        guard !busy else { return }
        busy = true
        message = nil
        defer { busy = false }
        do {
            try await work()
        } catch StoreKitError.userCancelled {
            // Asked for.
        } catch {
            message = error.localizedDescription
        }
    }

    #if DEBUG
    /// As on a first start, for the UI tests.
    func forget() {
        FreeClips().forget()
        left = FreeClips().left()
    }
    #endif
}

/// Shown when the day's free clips are used up, and from Settings.
struct UnlockView: View {
    let model: AppModel
    @Environment(\.purchase) private var purchase
    @State private var chosen = Unlock.lifetime
    @State private var managing = false

    private var unlock: Unlock { model.unlock }

    var body: some View {
        ScrollView {
            VStack(spacing: 20) {
                VoiceOrb(
                    palette: model.palette(of: model.speaker), form: 1, active: false, level: model.player.level(at:))
                    .frame(width: 128, height: 128)
                VStack(spacing: 8) {
                    Text(title).font(Theme.display(28)).tracking(-0.5)
                    Text(detail).foregroundStyle(Theme.muted)
                }
                .multilineTextAlignment(.center)
                if unlock.unlocked { manage }
                if unlock.owned?.contains(Unlock.lifetime) == true {
                    EmptyView()
                } else if unlock.products.isEmpty {
                    if !unlock.unlocked { closed }
                } else {
                    offers
                }
                if let message = unlock.message {
                    Text(message).font(.footnote).multilineTextAlignment(.center)
                }
                footer
            }
            .frame(maxWidth: 460)
            .padding(.horizontal, 20).padding(.vertical, 16)
            .frame(maxWidth: .infinity)
        }
        .scrollBounceBehavior(.basedOnSize)
        .background(Theme.background.ignoresSafeArea())
        .foregroundStyle(Theme.ink)
        .tint(Theme.accentText)
        .disabled(unlock.busy)
        .task {
            await unlock.refresh()
            await unlock.load()
        }
        .manageSubscriptionsSheet(isPresented: $managing)
    }

    private var title: String {
        if unlock.unlocked { return "Unlimited clips" }
        return unlock.left == 0 ? "Today's \(FreeClips.daily) free clips are used" : "Make as many clips as you like"
    }

    private var detail: String {
        if unlock.owned?.contains(Unlock.lifetime) == true { return "Yours for good. Thank you!" }
        if unlock.unlocked { return "Your weekly plan is on. Thank you!" }
        return "You get \(FreeClips.daily) new clips a day for free. Unlock Vocula to make as many as you like. Playing, effects, sharing and recording stay free."
    }

    // MARK: Buying

    /// On the weekly plan, only what is left to buy.
    private var open: [Product] { unlock.products.filter { unlock.owned?.contains($0.id) != true } }

    private var offers: some View {
        VStack(spacing: 10) {
            ForEach(open) { product in offer(product) }
            if let product = open.first(where: { $0.id == chosen }) {
                Button { Task { await unlock.buy(product, with: purchase) } } label: {
                    Group {
                        if unlock.busy {
                            ProgressView()
                        } else {
                            Text(product.id == Unlock.weekly ? "Subscribe for \(product.displayPrice) a week" : "Unlock for \(product.displayPrice)")
                        }
                    }
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(Pill(prominent: true))
                .padding(.top, 6)
                Text(product.id == Unlock.weekly
                    ? "Your Apple Account is charged \(product.displayPrice) now and every week, until you cancel in your App Store settings at least a day before the next week."
                    : unlock.unlocked ? "You pay once. Then cancel the weekly plan, as you no longer need it."
                    : "Your Apple Account is charged once. Nothing renews.")
                    .font(.footnote).foregroundStyle(Theme.muted).multilineTextAlignment(.center)
            }
        }
        .onAppear {
            if !open.contains(where: { $0.id == chosen }), let first = open.first { chosen = first.id }
        }
    }

    private func offer(_ product: Product) -> some View {
        let on = product.id == chosen
        return Button { chosen = product.id } label: {
            HStack(spacing: 12) {
                Image(systemName: on ? "checkmark.circle.fill" : "circle")
                    .font(.title3).foregroundStyle(on ? Theme.accentText : Theme.muted)
                VStack(alignment: .leading, spacing: 2) {
                    Text(product.displayName).font(.headline)
                    Text(product.id == Unlock.weekly ? "Cancel any time" : "Pay once, keep it")
                        .font(.footnote).foregroundStyle(Theme.muted)
                }
                Spacer(minLength: 8)
                Text(product.id == Unlock.weekly ? "\(product.displayPrice) a week" : product.displayPrice).font(.headline)
            }
            .padding(16)
            .background(Theme.surface, in: RoundedRectangle(cornerRadius: 20))
            .overlay(RoundedRectangle(cornerRadius: 20).stroke(on ? Theme.accent : Theme.line, lineWidth: on ? 2 : 1))
            .contentShape(RoundedRectangle(cornerRadius: 20))
        }
        .buttonStyle(Press())
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    private var closed: some View {
        VStack(spacing: 12) {
            if unlock.loading {
                ProgressView()
            } else {
                Text("The App Store can't be reached right now.").foregroundStyle(Theme.muted)
                Button("Try again") { Task { await unlock.load() } }.buttonStyle(Pill())
            }
        }
    }

    @ViewBuilder private var manage: some View {
        if unlock.owned?.contains(Unlock.weekly) == true {
            if unlock.owned?.contains(Unlock.lifetime) == true {
                Text("You still have the weekly plan too. Cancel it, as you no longer need it.")
                    .font(.footnote).multilineTextAlignment(.center)
            }
            Button("Manage subscription") { managing = true }.buttonStyle(Pill())
        }
    }

    private var footer: some View {
        HStack(spacing: 20) {
            if !unlock.unlocked { Button("Restore purchases") { Task { await unlock.restore() } }.linkStyle() }
            Link("Terms", destination: URL(string: "https://www.apple.com/legal/internet-services/itunes/dev/stdeula/")!)
                .frame(minHeight: 44)
            Link("Privacy", destination: privacyPolicy).frame(minHeight: 44)
        }
        .font(.footnote)
    }
}
