import Foundation

private func check(_ condition: @autoclosure () throws -> Bool, _ message: String) throws {
    if try !condition() {
        throw NSError(domain: "AyuVisualNFTTests", code: 1, userInfo: [NSLocalizedDescriptionKey: message])
    }
}

private func expect(_ error: VisualNFTError, _ operation: () throws -> Void) throws {
    do {
        try operation()
        try check(false, "Missing error: \(error)")
    } catch let actual as VisualNFTError {
        try check(actual == error, "Expected \(error), got \(actual)")
    }
}

private func run() throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    let store = VisualNFTStore<String>(directory: root)
    defer { try? FileManager.default.removeItem(at: root) }
    let a: Int64 = 10
    let b: Int64 = 11
    let channel: Int64 = 4_294_967_307
    let stars = VisualNFTPrice(currency: .stars, units: 350)
    let gram = VisualNFTPrice(currency: .gram, units: 1_230_000_001)

    try check(!store.read(a).enabled, "Feature is opt-in")
    try expect(.disabled) {
        try store.edit(a) { _ = try $0.acquire("model", sourceKey: "Gift-1", buyer: a, recipient: a) }
    }
    try store.edit(a) { $0.enabled = true; $0.currencies = [.stars, .gram] }
    try check(store.read(b).collection(of: a).isEmpty, "Accounts leak into one another")
    try check(store.read(a).balance(a, .stars) == 1_000 && store.read(a).balance(a, .gram) == 100_000_000_000, "Wrong initial balances")

    let gift = try store.edit(a) { try $0.acquire("model / pattern / backdrop", sourceKey: "Gift-1", buyer: a, recipient: a) }
    try expect(.alreadyImported) {
        try store.edit(a) { _ = try $0.acquire("same", sourceKey: "gift-1", buyer: a, recipient: b, price: stars, gift: true) }
    }
    try expect(.premiumRequired) { try store.edit(a) { try $0.wear(gift, by: a, premium: false) } }
    try store.edit(a) { try $0.wear(gift, by: a, premium: true) }
    try check(store.read(a).wearing(by: a, premium: false) == nil, "Turn off Local Premium to hide the badge")
    try store.edit(a) { try $0.setListing(gift, by: a, price: stars) }
    try store.edit(a) { try $0.setListing(gift, by: a, price: gram) }
    try expect(.changedListing) {
        try store.edit(a) { try $0.buy(gift, buyer: b, seller: a, recipient: b, expected: stars) }
    }
    try expect(.noSelfPurchase) {
        try store.edit(a) { try $0.buy(gift, buyer: a, seller: a, recipient: a, expected: gram) }
    }
    try store.edit(a) { try $0.setListing(gift, by: a, price: nil) }
    try check(store.read(a).offers().isEmpty, "Unlisted lot is still for sale")
    try store.edit(a) { try $0.setListing(gift, by: a, price: gram); $0.enabled = false }
    try check(store.read(a).collection(of: a).isEmpty && store.read(a).offers().isEmpty && store.read(a).wearing(by: a, premium: true) == nil, "Master toggle did not hide views")
    try expect(.disabled) {
        try store.edit(a) { try $0.transfer(gift, from: a, to: b) }
    }
    let restarted = VisualNFTStore<String>(directory: root)
    try check(!restarted.read(a).enabled, "Master setting did not persist")
    try restarted.edit(a) { $0.enabled = true }
    try check(restarted.read(a).wearing(by: a, premium: true)?.id == gift && restarted.read(a).offers().first?.listing == gram, "Switch erased the collection, listing, or badge")
    try restarted.edit(a) { $0.currencies.remove(.gram) }
    try expect(.currencyDisabled) {
        try restarted.edit(a) { try $0.buy(gift, buyer: b, seller: a, recipient: b, expected: gram) }
    }
    try check(restarted.read(a).balance(b, .stars) == 1_000 && restarted.read(a).balance(b, .gram) == nil, "Switches not independent")
    try restarted.edit(a) { $0.currencies.insert(.gram) }
    try restarted.edit(a) { try $0.buy(gift, buyer: b, seller: a, recipient: b, expected: gram) }
    try check(restarted.read(a).balance(a, .gram) == 101_205_400_000 && restarted.read(a).balance(b, .gram) == 98_769_999_999, "Local sale is not balanced")
    try check(restarted.read(a).balance(a, .stars) == 1_000 && restarted.read(a).wearing(by: a, premium: true) == nil, "GRAM sale changed Stars or left the old badge on")
    try expect(.notFound) { try restarted.edit(a) { try $0.transfer(gift, from: a, to: channel) } }
    try restarted.edit(a) { try $0.transfer(gift, from: b, to: channel, gift: true) }
    try check(restarted.read(a).collection(of: channel).first?.giftedBy == b && restarted.read(a).balance(b, .gram) == 98_769_999_999, "Free channel gift changed balance or did not arrive")
    let selfGift = try restarted.edit(a) { try $0.acquire("self", sourceKey: "Gift-2", buyer: a, recipient: a, price: stars, gift: true) }
    try expect(.insufficientFunds) { try restarted.edit(a) { _ = try $0.acquire("too much", sourceKey: "Gift-3", buyer: a, recipient: b, price: VisualNFTPrice(currency: .stars, units: 651), gift: true) } }
    try check(restarted.read(a).balance(a, .stars) == 650 && restarted.read(a).collection(of: b).isEmpty, "Rejected paid gift changed funds or ownership")
    try check(restarted.read(a).collection(of: a).first?.id == selfGift && restarted.read(a).item(selfGift)?.giftedBy == a, "Self-gift failed")
    let custom = try restarted.edit(a) { try $0.acquire("selected attributes", sourceKey: nil, buyer: a, recipient: a) }
    try restarted.edit(a) { try $0.setListing(custom, by: a, price: VisualNFTPrice(currency: .stars, units: 1_001)) }
    try expect(.insufficientFunds) {
        try restarted.edit(a) { try $0.buy(custom, buyer: b, seller: a, recipient: b, expected: VisualNFTPrice(currency: .stars, units: 1_001)) }
    }
    try restarted.edit(a) { try $0.setListing(custom, by: a, price: stars) }
    try restarted.edit(a) { try $0.buy(custom, buyer: b, seller: a, recipient: channel, expected: stars, gift: true) }
    let snapshot = try VisualNFTStore<String>(directory: root).read(a)
    try check(snapshot.balance(a, .stars) == 930 && snapshot.balance(b, .stars) == 650 && snapshot.item(custom)?.owner == channel && snapshot.item(custom)?.giftedBy == b, "Paid local gift did not persist with the correct buyer, seller, recipient and price")
    try check(VisualNFTPrice(currency: .stars, units: 1_000).proceeds == 800, "Stars proceeds must be 80%")
    try check(VisualNFTPrice(currency: .gram, units: 1_000_000_000).proceeds == 980_000_000, "GRAM proceeds must be 98%")
    try check(VisualNFTPrice(currency: .stars, units: Int64.max).proceeds > 0, "Commission calculation overflowed")
    try expect(.invalidPrice) { try restarted.edit(a) { try $0.setBalance(-1, peer: a, currency: .stars) } }
    let now = Date(timeIntervalSince1970: 10_000)
    try restarted.edit(a) { try $0.setBalance(25, peer: a, currency: .stars) }
    try restarted.edit(a) { try $0.transfer(selfGift, from: a, to: b, fee: VisualNFTPrice(currency: .stars, units: 25)) }
    try check(restarted.read(a).balance(a, .stars) == 0 && restarted.read(a).events(for: b).first?.kind == .transfer, "25 Stars transfer not recorded")
    let timed = try restarted.edit(a) { try $0.acquire("timed", sourceKey: nil, buyer: a, recipient: a) }
    let price = VisualNFTPrice(currency: .stars, units: 1_000)
    try restarted.edit(a) { try $0.setListing(timed, by: a, price: price, now: now, delay: 0) }
    let reload = VisualNFTStore<String>(directory: root)
    try check(!reload.read(a).hasDueSales(at: now.addingTimeInterval(4)) && reload.read(a).hasDueSales(at: now.addingTimeInterval(5)), "Minimum sale delay lost after restart")
    try reload.edit(a) { $0.enabled = false; $0.settleSales(at: now.addingTimeInterval(6)) }
    try reload.edit(a) { $0.enabled = true }
    try check(reload.read(a).item(timed) != nil, "Simulated sale ran while disabled")
    try reload.edit(a) { $0.settleSales(at: now.addingTimeInterval(6)) }
    try reload.edit(a) { $0.settleSales(at: now.addingTimeInterval(7)) }
    try check(reload.read(a).balance(a, .stars) == 800 && reload.read(a).item(timed) == nil && reload.read(a).events(for: a).first?.kind == .sale, "Timed sale did not settle exactly once")
    try reload.edit(a) { _ = try $0.acquire("ordinary gift", sourceKey: nil, buyer: a, recipient: b, price: stars, gift: true) }
    try reload.edit(a) { _ = try $0.acquire("ordinary gift", sourceKey: nil, buyer: a, recipient: a, price: stars) }
    try check(reload.read(a).balance(a, .stars) == 100 && reload.read(a).events(for: a).first?.kind == .purchase && reload.read(a).events(for: b).first?.kind == .gift, "Gift and purchase receipts not separated")
    // Legacy files omitted both event history and the sale deadline.
    let savePath = root.appendingPathComponent("10.json")
    let saved = try Data(contentsOf: savePath)
    var old = try JSONSerialization.jsonObject(with: saved) as! [String: Any]
    old.removeValue(forKey: "history")
    old["items"] = (old["items"] as! [[String: Any]]).map { original in
        var item = original
        item.removeValue(forKey: "saleDeadline")
        return item
    }
    try JSONSerialization.data(withJSONObject: old).write(to: savePath)
    let legacy = try VisualNFTStore<String>(directory: root).read(a)
    try check(legacy.balance(a, .stars) == 100 && legacy.collection(of: b).count == 2 && legacy.events(for: a).isEmpty, "Previous local data did not migrate")
    let blocker = root.appendingPathComponent("directory-is-a-file")
    try Data("block".utf8).write(to: blocker)
    let unwritable = VisualNFTStore<String>(directory: blocker)
    let invalidWriteSucceeded = (try? unwritable.edit(a) { $0.enabled = true }) != nil
    try check(!invalidWriteSucceeded, "Write into an invalid directory should not succeed")
    let invalid = root.appendingPathComponent("12.json")
    let invalidData = Data("invalid snapshot".utf8)
    try invalidData.write(to: invalid)
    do {
        try restarted.edit(12) { $0.enabled = true }
        try check(false, "An unreadable existing snapshot was replaced")
    } catch is DecodingError {}
    try check(Data(contentsOf: invalid) == invalidData, "Corrupt snapshot was not preserved")

    try check(VisualNFTPrice.marketQuote(currency: .gram, value: 1_230_000_001, nanos: 0)?.label == "1,230000001 GRAM", "Market GRAM is already in nano units")
    try check(VisualNFTPrice.marketQuote(currency: .stars, value: 350, nanos: 0)?.label == "350 Stars", "Market Stars count converted incorrectly")
    try check(VisualNFTPrice.marketQuote(currency: .stars, value: 350, nanos: 1) == nil, "Fractional Stars must not be silently rounded")
    try check(VisualNFTCurrency.stars.parse("1.2") == nil && VisualNFTCurrency.stars.parse("-1") == nil, "Accepted invalid Stars")
    try check(VisualNFTCurrency.gram.parse("1,230000001") == 1_230_000_001 && VisualNFTCurrency.gram.format(1_230_000_001) == "1,230000001", "GRAM precision was lost")
    try check(VisualNFTCurrency.gram.parse("9223372036,854775807") == Int64.max, "Incorrect upper bound")
    try check(VisualNFTCurrency.gram.parse("9223372036,854775808") == nil && VisualNFTCurrency.gram.parse("1,0000000001") == nil, "Accepted overflow or unsupported precision")
    for link in ["https://t.me/nft/Test-1?single", "t.me/nft/Test-1/", "tg://nft?slug=Test-1"] {
        try check(VisualNFTLink.slug(link) == "Test-1", "Rejected valid NFT link: \(link)")
    }
    for link in ["https://other.invalid/nft/Test-1", "https://t.me@other.invalid/nft/Test-1", "https://t.me/nft/Test%2F-1", "https://t.me/nft//Test-1", "tg://nft?slug=Test-1&slug=Test-2"] {
        try check(VisualNFTLink.slug(link) == nil, "Accepted invalid NFT link: \(link)")
    }
}

do {
    try run()
    print("Visual NFT: ledger, persistence, currency and link tests passed")
} catch {
    FileHandle.standardError.write(Data("\(error.localizedDescription)\n".utf8))
    exit(1)
}
