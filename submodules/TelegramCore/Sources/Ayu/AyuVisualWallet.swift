import Foundation
import SwiftSignalKit
import Postbox

/// Read side of the local "visual wallet". The UI module (`AyuVisualNFTUI`) owns the ledger and mirrors the numbers
/// here, so the core can show them in `StarsContext` from the first frame and refuse real gift payments while the
/// simulation is on. Nothing here is sent anywhere.
public enum AyuVisualWallet {
    public static let didChange = Notification.Name("AyuVisualWallet.didChange")
    private static let defaults = UserDefaults.standard

    private static func key(_ accountId: Int64, _ suffix: String) -> String {
        return "ayu.visualWallet.\(accountId).\(suffix)"
    }

    /// The simulation is on for this account.
    public static func isActive(accountId: Int64) -> Bool {
        return defaults.bool(forKey: key(accountId, "active"))
    }

    /// The visual balance in the currency's smallest units, or nil when the simulation (or this currency) is off.
    public static func balance(accountId: Int64, ton: Bool) -> Int64? {
        guard isActive(accountId: accountId) else {
            return nil
        }
        return (defaults.object(forKey: key(accountId, ton ? "gram" : "stars")) as? NSNumber)?.int64Value
    }

    public static func publish(accountId: Int64, active: Bool, stars: Int64?, gram: Int64?) {
        defaults.set(active, forKey: key(accountId, "active"))
        if let stars {
            defaults.set(NSNumber(value: stars), forKey: key(accountId, "stars"))
        } else {
            defaults.removeObject(forKey: key(accountId, "stars"))
        }
        if let gram {
            defaults.set(NSNumber(value: gram), forKey: key(accountId, "gram"))
        } else {
            defaults.removeObject(forKey: key(accountId, "gram"))
        }
        NotificationCenter.default.post(name: didChange, object: nil)
    }

    /// Fires now and after every change of the visual wallet.
    public static var changes: Signal<Void, NoError> {
        return Signal { subscriber in
            subscriber.putNext(Void())
            let observer = NotificationCenter.default.addObserver(forName: didChange, object: nil, queue: .main) { _ in
                subscriber.putNext(Void())
            }
            return ActionDisposable {
                NotificationCenter.default.removeObserver(observer)
            }
        }
    }

    /// Supplies the visual gifts a peer holds on this account. Set by `AyuVisualNFTUI`.
    public static var giftProvider: ((_ accountId: Int64, _ peerId: PeerId) -> [ProfileGiftsContext.State.StarGift])?

    static func mergeGifts(_ state: ProfileGiftsContext.State, accountId: Int64, peerId: PeerId) -> ProfileGiftsContext.State {
        guard isActive(accountId: accountId), let provider = giftProvider else {
            return state
        }
        let local = provider(accountId, peerId)
        if local.isEmpty {
            return state
        }
        var result = state
        result.gifts = local + state.gifts
        result.filteredGifts = local + state.filteredGifts
        result.count = (state.count ?? Int32(state.gifts.count)) + Int32(local.count)
        return result
    }

    static func apply(_ state: StarsContext.State?, accountId: Int64, ton: Bool) -> StarsContext.State? {
        guard let original = state, let value = balance(accountId: accountId, ton: ton) else {
            return state
        }
        var result = original
        result.balance = StarsAmount(value: value, nanos: 0)
        return result
    }
}

extension BotPaymentInvoiceSource {
    /// Every payment that moves a star gift. While the simulation is on none of them may reach the server.
    var ayuIsGiftPayment: Bool {
        switch self {
        case .starGift, .starGiftUpgrade, .starGiftTransfer, .starGiftResale, .starGiftPrepaidUpgrade, .starGiftDropOriginalDetails, .starGiftAuctionBid:
            return true
        default:
            return false
        }
    }
}
