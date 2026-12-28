import Foundation
import Postbox

func swipeGramHidesSponsoredMessages() -> Bool {
    return UserDefaults.standard.bool(forKey: "SwipeGram.hidesSponsoredMessages")
}

func swipeGramBlockedUserIds() -> Set<Int64> {
    let values = UserDefaults.standard.array(forKey: "SwipeGram.blockedUserIds") as? [NSNumber] ?? []
    return Set(values.map { $0.int64Value })
}

func swipeGramIsUserBlocked(_ peerId: PeerId?) -> Bool {
    guard let peerId else {
        return false
    }
    return swipeGramBlockedUserIds().contains(peerId.toInt64())
}
