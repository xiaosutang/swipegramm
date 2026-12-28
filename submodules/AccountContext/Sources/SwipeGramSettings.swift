import Foundation

public enum SwipeGramGalleryPagingMode: Int, CaseIterable {
    case off = 0
    case photosAndVideos = 1
    case videosOnly = 2
    case photosOnly = 3

    public var title: String {
        switch self {
        case .off:
            return "关闭"
        case .photosAndVideos:
            return "图片和视频"
        case .videosOnly:
            return "仅视频"
        case .photosOnly:
            return "仅图片"
        }
    }
}

public enum SwipeGramHiddenSettingsItem: String, CaseIterable {
    case premium
    case stars
    case ton
    case business
    case sendGift
    case support
    case faq
    case tips

    public var title: String {
        switch self {
        case .premium:
            return "Telegram Premium"
        case .stars:
            return "我的星币"
        case .ton:
            return "我的 TON"
        case .business:
            return "Telegram Business"
        case .sendGift:
            return "发送礼物"
        case .support:
            return "提问 / 支持"
        case .faq:
            return "Telegram FAQ"
        case .tips:
            return "Telegram 提示"
        }
    }
}

public final class SwipeGramSettings {
    public static let didChangeNotification = Notification.Name("SwipeGramSettings.didChangeNotification")

    private static let galleryPagingModeKey = "SwipeGram.galleryPagingMode"
    private static let tripleTapForwardKey = "SwipeGram.tripleTapForward"
    private static let hidesVoiceButtonKey = "SwipeGram.hideVoiceButton"
    private static let hidesSponsoredMessagesKey = "SwipeGram.hidesSponsoredMessages"
    private static let showsUserIDInProfileKey = "SwipeGram.showsUserIDInProfile"
    private static let showsUserDCInProfileKey = "SwipeGram.showsUserDCInProfile"
    private static let showsRegistrationDateInProfileKey = "SwipeGram.showsRegistrationDateInProfile"
    private static let hiddenSettingsItemsKey = "SwipeGram.hiddenSettingsItems"
    private static let blockedUserIdsKey = "SwipeGram.blockedUserIds"

    public static var hidesSponsoredMessages: Bool {
        get {
            return UserDefaults.standard.bool(forKey: SwipeGramSettings.hidesSponsoredMessagesKey)
        }
        set {
            UserDefaults.standard.set(newValue, forKey: SwipeGramSettings.hidesSponsoredMessagesKey)
            NotificationCenter.default.post(name: SwipeGramSettings.didChangeNotification, object: nil)
        }
    }

    public static var showsUserIDInProfile: Bool {
        get {
            return UserDefaults.standard.bool(forKey: SwipeGramSettings.showsUserIDInProfileKey)
        }
        set {
            UserDefaults.standard.set(newValue, forKey: SwipeGramSettings.showsUserIDInProfileKey)
            NotificationCenter.default.post(name: SwipeGramSettings.didChangeNotification, object: nil)
        }
    }

    public static var showsUserDCInProfile: Bool {
        get {
            return UserDefaults.standard.bool(forKey: SwipeGramSettings.showsUserDCInProfileKey)
        }
        set {
            UserDefaults.standard.set(newValue, forKey: SwipeGramSettings.showsUserDCInProfileKey)
            NotificationCenter.default.post(name: SwipeGramSettings.didChangeNotification, object: nil)
        }
    }

    public static var showsRegistrationDateInProfile: Bool {
        get {
            return UserDefaults.standard.bool(forKey: SwipeGramSettings.showsRegistrationDateInProfileKey)
        }
        set {
            UserDefaults.standard.set(newValue, forKey: SwipeGramSettings.showsRegistrationDateInProfileKey)
            NotificationCenter.default.post(name: SwipeGramSettings.didChangeNotification, object: nil)
        }
    }

    public static var hiddenSettingsItems: Set<SwipeGramHiddenSettingsItem> {
        get {
            let rawValues = UserDefaults.standard.stringArray(forKey: SwipeGramSettings.hiddenSettingsItemsKey) ?? []
            return Set(rawValues.compactMap { SwipeGramHiddenSettingsItem(rawValue: $0) })
        }
        set {
            UserDefaults.standard.set(newValue.map { $0.rawValue }, forKey: SwipeGramSettings.hiddenSettingsItemsKey)
            NotificationCenter.default.post(name: SwipeGramSettings.didChangeNotification, object: nil)
        }
    }

    public static func isSettingsItemHidden(_ item: SwipeGramHiddenSettingsItem) -> Bool {
        return self.hiddenSettingsItems.contains(item)
    }

    public static var blockedUserIds: [Int64] {
        get {
            let values = UserDefaults.standard.array(forKey: SwipeGramSettings.blockedUserIdsKey) as? [NSNumber] ?? []
            return values.map { $0.int64Value }
        }
        set {
            UserDefaults.standard.set(newValue.map { NSNumber(value: $0) }, forKey: SwipeGramSettings.blockedUserIdsKey)
            NotificationCenter.default.post(name: SwipeGramSettings.didChangeNotification, object: nil)
        }
    }

    public static func isUserBlocked(_ userId: Int64) -> Bool {
        return self.blockedUserIds.contains(userId)
    }

    public static func setUserBlocked(_ userId: Int64, blocked: Bool) {
        var ids = self.blockedUserIds
        if blocked {
            if !ids.contains(userId) {
                ids.append(userId)
            }
        } else {
            ids.removeAll(where: { $0 == userId })
        }
        self.blockedUserIds = ids
    }

    public static var galleryPagingMode: SwipeGramGalleryPagingMode {
        get {
            if let raw = UserDefaults.standard.object(forKey: SwipeGramSettings.galleryPagingModeKey) as? NSNumber, let value = SwipeGramGalleryPagingMode(rawValue: raw.intValue) {
                return value
            }
            return .off
        }
        set {
            UserDefaults.standard.set(NSNumber(value: newValue.rawValue), forKey: SwipeGramSettings.galleryPagingModeKey)
            NotificationCenter.default.post(name: SwipeGramSettings.didChangeNotification, object: nil)
        }
    }

    public static var isTripleTapForwardEnabled: Bool {
        get {
            return UserDefaults.standard.bool(forKey: SwipeGramSettings.tripleTapForwardKey)
        }
        set {
            UserDefaults.standard.set(newValue, forKey: SwipeGramSettings.tripleTapForwardKey)
            NotificationCenter.default.post(name: SwipeGramSettings.didChangeNotification, object: nil)
        }
    }

    public static var hidesVoiceButton: Bool {
        get {
            return UserDefaults.standard.bool(forKey: SwipeGramSettings.hidesVoiceButtonKey)
        }
        set {
            UserDefaults.standard.set(newValue, forKey: SwipeGramSettings.hidesVoiceButtonKey)
            NotificationCenter.default.post(name: SwipeGramSettings.didChangeNotification, object: nil)
        }
    }
}
