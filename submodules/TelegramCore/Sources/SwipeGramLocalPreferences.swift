import Foundation
import Postbox

private func swipeGramScopedKey(_ base: String, accountId: Int64) -> String {
    return "\(base).account.\(accountId)"
}

func swipeGramHidesSponsoredMessages(accountId: Int64) -> Bool {
    let defaults = UserDefaults.standard
    let key = swipeGramScopedKey("SwipeGram.hidesSponsoredMessages", accountId: accountId)
    if defaults.object(forKey: key) != nil {
        return defaults.bool(forKey: key)
    }
    return defaults.bool(forKey: "SwipeGram.hidesSponsoredMessages")
}

func swipeGramBlockedUserIds(accountId: Int64) -> Set<Int64> {
    let defaults = UserDefaults.standard
    let key = swipeGramScopedKey("SwipeGram.blockedUserIds", accountId: accountId)
    let values: [NSNumber]
    if let scoped = defaults.array(forKey: key) as? [NSNumber] {
        values = scoped
    } else {
        values = defaults.array(forKey: "SwipeGram.blockedUserIds") as? [NSNumber] ?? []
    }
    return Set(values.map { $0.int64Value })
}

func swipeGramIsUserBlocked(_ peerId: PeerId?, accountId: Int64) -> Bool {
    guard let peerId else {
        return false
    }
    return swipeGramBlockedUserIds(accountId: accountId).contains(peerId.toInt64())
}
