import Foundation

// This ledger has no Telegram dependencies. All peer IDs are namespaced within
// a local account, and a collectible's UUID is never a Telegram gift reference.
enum VisualNFTCurrency: String, Codable, CaseIterable {
    case stars, gram

    var label: String { self == .stars ? "Stars" : "GRAM" }
    var openingBalance: Int64 { self == .stars ? 1_000 : 100_000_000_000 }
    private var scale: Int64 { self == .stars ? 1 : 1_000_000_000 }

    func parse(_ text: String) -> Int64? {
        let parts = text.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: ",", with: ".").split(separator: ".", omittingEmptySubsequences: false)
        guard let whole = parts.first, !whole.isEmpty,
              whole.utf8.allSatisfy({ (48...57).contains($0) }), let value = Int64(whole),
              parts.count <= (self == .stars ? 1 : 2) else { return nil }
        let (units, overflow) = value.multipliedReportingOverflow(by: scale)
        guard !overflow else { return nil }
        if parts.count == 1 { return units }
        let fraction = parts[1]
        guard (1...9).contains(fraction.count), fraction.utf8.allSatisfy({ (48...57).contains($0) }),
              let nanos = Int64(String(fraction) + String(repeating: "0", count: 9 - fraction.count)) else { return nil }
        let (result, sumOverflow) = units.addingReportingOverflow(nanos)
        return sumOverflow ? nil : result
    }

    func format(_ amount: Int64) -> String {
        let remainder = amount % scale
        guard remainder != 0 else { return "\(amount / scale)" }
        var fraction = String(remainder)
        fraction = String(repeating: "0", count: 9 - fraction.count) + fraction
        while fraction.last == "0" { fraction.removeLast() }
        return "\(amount / scale),\(fraction)"
    }
}

struct VisualNFTPrice: Codable, Equatable {
    let currency: VisualNFTCurrency
    let units: Int64
    var label: String { "\(currency.format(units)) \(currency.label)" }

    /// Market encodes Stars as whole stars plus nanos, and GRAM as a count of nanograms already.
    static func marketQuote(currency: VisualNFTCurrency, value: Int64, nanos: Int32) -> Self? {
        guard value > 0, nanos == 0 else { return nil }
        return Self(currency: currency, units: value)
    }
}

enum VisualNFTError: Error, Equatable {
    case disabled, currencyDisabled, premiumRequired, notFound, invalidPeer, invalidPrice, insufficientFunds
    case alreadyImported, noSelfPurchase, changedListing, balanceOverflow
}

struct VisualNFTItem<Art: Codable>: Codable {
    var id = UUID()
    let sourceKey: String?
    let art: Art
    var owner: Int64
    var listing: VisualNFTPrice?
    var giftedBy: Int64?
}

struct VisualNFTLedger<Art: Codable>: Codable {
    var enabled = false
    var currencies: Set<VisualNFTCurrency> = []
    private(set) var items: [VisualNFTItem<Art>] = []
    private var wallets: [Int64: [VisualNFTCurrency: Int64]] = [:]
    private var worn: [Int64: UUID] = [:]

    func collection(of peer: Int64) -> [VisualNFTItem<Art>] {
        enabled ? items.filter { $0.owner == peer } : []
    }

    func item(_ id: UUID) -> VisualNFTItem<Art>? {
        enabled ? items.first { $0.id == id } : nil
    }

    func offers() -> [VisualNFTItem<Art>] {
        enabled ? items.filter { $0.listing != nil } : []
    }

    func wearing(by peer: Int64, premium: Bool) -> VisualNFTItem<Art>? {
        guard enabled, premium, let id = worn[peer], let item = item(id), item.owner == peer else { return nil }
        return item
    }

    func balance(_ peer: Int64, _ currency: VisualNFTCurrency) -> Int64? {
        guard currencies.contains(currency) else { return nil }
        return funds(peer, currency)
    }

    private func funds(_ peer: Int64, _ currency: VisualNFTCurrency) -> Int64 {
        wallets[peer]?[currency] ?? currency.openingBalance
    }

    private func check(_ peers: Int64...) throws {
        guard enabled else { throw VisualNFTError.disabled }
        guard peers.allSatisfy({ $0 != 0 }) else { throw VisualNFTError.invalidPeer }
    }

    private func check(_ price: VisualNFTPrice) throws {
        guard price.units > 0 else { throw VisualNFTError.invalidPrice }
        guard currencies.contains(price.currency) else { throw VisualNFTError.currencyDisabled }
    }

    private func index(_ id: UUID, owner: Int64) throws -> Int {
        guard let index = items.firstIndex(where: { $0.id == id && $0.owner == owner }) else { throw VisualNFTError.notFound }
        return index
    }

    @discardableResult
    mutating func acquire(_ art: Art, sourceKey: String?, buyer: Int64, recipient: Int64, price: VisualNFTPrice? = nil, gift: Bool = false) throws -> UUID {
        try check(buyer, recipient)
        let key = sourceKey?.lowercased()
        if let key, items.contains(where: { $0.sourceKey == key }) { throw VisualNFTError.alreadyImported }
        if let price {
            try check(price)
            let balance = funds(buyer, price.currency)
            guard balance >= price.units else { throw VisualNFTError.insufficientFunds }
            wallets[buyer, default: [:]][price.currency] = balance - price.units
        }
        let item = VisualNFTItem(sourceKey: key, art: art, owner: recipient, giftedBy: gift ? buyer : nil)
        items.insert(item, at: 0)
        return item.id
    }

    mutating func wear(_ id: UUID?, by peer: Int64, premium: Bool) throws {
        try check(peer)
        guard premium else { throw VisualNFTError.premiumRequired }
        if let id { _ = try index(id, owner: peer) }
        worn[peer] = id
    }

    mutating func setListing(_ id: UUID, by seller: Int64, price: VisualNFTPrice?) throws {
        try check(seller)
        let index = try index(id, owner: seller)
        if let price { try check(price) }
        items[index].listing = price
    }

    private mutating func handOff(_ index: Int, from owner: Int64, to recipient: Int64, giftedBy: Int64?) {
        if owner != recipient && worn[owner] == items[index].id { worn.removeValue(forKey: owner) }
        items[index].owner = recipient
        items[index].listing = nil
        items[index].giftedBy = giftedBy
    }

    mutating func transfer(_ id: UUID, from owner: Int64, to recipient: Int64, gift: Bool = false) throws {
        try check(owner, recipient)
        let index = try index(id, owner: owner)
        if owner == recipient && !gift { throw VisualNFTError.invalidPeer }
        handOff(index, from: owner, to: recipient, giftedBy: gift ? owner : nil)
    }

    mutating func buy(_ id: UUID, buyer: Int64, seller: Int64, recipient: Int64, expected: VisualNFTPrice, gift: Bool = false) throws {
        try check(buyer, seller, recipient)
        guard buyer != seller, recipient != seller else { throw VisualNFTError.noSelfPurchase }
        let index = try self.index(id, owner: seller)
        guard let price = items[index].listing, price == expected else { throw VisualNFTError.changedListing }
        try check(price)
        let buyerFunds = funds(buyer, price.currency)
        guard buyerFunds >= price.units else { throw VisualNFTError.insufficientFunds }
        let (sellerFunds, overflow) = funds(seller, price.currency).addingReportingOverflow(price.units)
        guard !overflow else { throw VisualNFTError.balanceOverflow }
        wallets[buyer, default: [:]][price.currency] = buyerFunds - price.units
        wallets[seller, default: [:]][price.currency] = sellerFunds
        handOff(index, from: seller, to: recipient, giftedBy: gift ? buyer : nil)
    }
}

/// One atomic snapshot per signed-in account. Never overwrite an unreadable snapshot.
final class VisualNFTStore<Art: Codable> {
    private let directory: URL
    private let lock = NSLock()
    private var cache: [Int64: VisualNFTLedger<Art>] = [:]
    init(directory: URL) { self.directory = directory }

    private func url(_ account: Int64) -> URL { directory.appendingPathComponent("\(account).json") }

    private func load(_ account: Int64) throws -> VisualNFTLedger<Art> {
        guard account != 0 else { throw VisualNFTError.invalidPeer }
        if let saved = cache[account] { return saved }
        let value: VisualNFTLedger<Art>
        do {
            value = try JSONDecoder().decode(VisualNFTLedger<Art>.self, from: Data(contentsOf: url(account)))
        } catch {
            let problem = error as NSError
            let missing = (problem.domain == NSCocoaErrorDomain && (problem.code == CocoaError.fileReadNoSuchFile.rawValue || problem.code == CocoaError.fileNoSuchFile.rawValue))
                || (problem.domain == NSPOSIXErrorDomain && problem.code == Int(POSIXErrorCode.ENOENT.rawValue))
            guard missing else { throw error }
            value = VisualNFTLedger()
        }
        cache[account] = value
        return value
    }

    func read(_ account: Int64) throws -> VisualNFTLedger<Art> {
        lock.lock()
        defer { lock.unlock() }
        return try load(account)
    }

    @discardableResult
    func edit<T>(_ account: Int64, _ body: (inout VisualNFTLedger<Art>) throws -> T) throws -> T {
        lock.lock()
        defer { lock.unlock() }
        var value = try load(account)
        let result = try body(&value)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        #if os(iOS)
        var localDirectory = directory
        var attributes = URLResourceValues()
        attributes.isExcludedFromBackup = true
        try localDirectory.setResourceValues(attributes)
        #endif
        try JSONEncoder().encode(value).write(to: url(account), options: .atomic)
        cache[account] = value
        return result
    }
}

// Only the collectible identifier is used in the read-only Telegram lookup.
enum VisualNFTLink {
    static func slug(_ text: String) -> String? {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let candidate = text.lowercased().hasPrefix("t.me/") ? "https://\(text)" : text
        guard let url = URLComponents(string: candidate), let scheme = url.scheme?.lowercased(),
              url.user == nil, url.password == nil, url.port == nil else { return nil }
        let slug: String
        switch (scheme, url.host?.lowercased()) {
        case ("https", "t.me"), ("https", "telegram.me"):
            let parts = url.percentEncodedPath.split(separator: "/", omittingEmptySubsequences: false)
            guard (parts.count == 3 || (parts.count == 4 && parts[3].isEmpty)),
                  parts[0].isEmpty, parts[1].lowercased() == "nft", let decoded = parts[2].removingPercentEncoding else { return nil }
            slug = decoded
        case ("tg", "nft"):
            let slugs = url.queryItems?.filter { $0.name == "slug" } ?? []
            guard url.path.isEmpty, slugs.count == 1, let decoded = slugs[0].value else { return nil }
            slug = decoded
        default:
            return nil
        }
        guard slug.utf8.count <= 100, slug.range(of: #"^[A-Za-z0-9]+(?:-[A-Za-z0-9]+)*-[0-9]+$"#, options: .regularExpression) != nil else { return nil }
        return slug
    }
}
