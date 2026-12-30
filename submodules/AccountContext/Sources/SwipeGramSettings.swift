import Foundation
import TelegramCore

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

    public let accountId: Int64

    private static let galleryPagingModeKey = "SwipeGram.galleryPagingMode"
    private static let tripleTapForwardKey = "SwipeGram.tripleTapForward"
    private static let hidesVoiceButtonKey = "SwipeGram.hideVoiceButton"
    private static let hidesSponsoredMessagesKey = "SwipeGram.hidesSponsoredMessages"
    private static let showsUserIDInProfileKey = "SwipeGram.showsUserIDInProfile"
    private static let showsUserDCInProfileKey = "SwipeGram.showsUserDCInProfile"
    private static let showsRegistrationDateInProfileKey = "SwipeGram.showsRegistrationDateInProfile"
    private static let hidesPhoneNumberInSettingsKey = "SwipeGram.hidesPhoneNumberInSettings"
    private static let hiddenSettingsItemsKey = "SwipeGram.hiddenSettingsItems"
    private static let blockedUserIdsKey = "SwipeGram.blockedUserIds"
    private static let lowHeatModeKey = "SwipeGram.lowHeatMode"

    public init(accountId: Int64) {
        self.accountId = accountId
    }

    public static func forAccount(_ accountId: Int64) -> SwipeGramSettings {
        return SwipeGramSettings(accountId: accountId)
    }

    public static func forAccount(_ context: AccountContext) -> SwipeGramSettings {
        return SwipeGramSettings(accountId: context.account.id.int64)
    }

    private func scopedKey(_ base: String) -> String {
        return "\(base).account.\(self.accountId)"
    }

    private func boolValue(_ base: String) -> Bool {
        let defaults = UserDefaults.standard
        let key = self.scopedKey(base)
        if defaults.object(forKey: key) != nil {
            return defaults.bool(forKey: key)
        }
        return defaults.bool(forKey: base)
    }

    private func setBool(_ value: Bool, _ base: String) {
        UserDefaults.standard.set(value, forKey: self.scopedKey(base))
        NotificationCenter.default.post(name: SwipeGramSettings.didChangeNotification, object: nil)
    }

    private static var sharedDefaults: UserDefaults? {
        var bundleId = Bundle.main.bundleIdentifier ?? ""
        let suffixes = [".NotificationService", ".NotificationContent", ".Share", ".SiriIntents", ".WidgetKitWidget", ".BroadcastUpload", ".WatchApp"]
        for suffix in suffixes where bundleId.hasSuffix(suffix) {
            bundleId = String(bundleId.dropLast(suffix.count))
        }
        if bundleId.isEmpty {
            return nil
        }
        return UserDefaults(suiteName: "group.\(bundleId)")
    }

    public static func estimatedRegistrationDate(userId: Int64) -> String? {
        guard userId > 0 else {
            return nil
        }
        let year: Int
        switch userId {
        case ..<10_000_000:
            year = 2013
        case ..<40_000_000:
            year = 2014
        case ..<90_000_000:
            year = 2015
        case ..<150_000_000:
            year = 2016
        case ..<250_000_000:
            year = 2017
        case ..<400_000_000:
            year = 2018
        case ..<700_000_000:
            year = 2019
        case ..<1_200_000_000:
            year = 2020
        case ..<2_000_000_000:
            year = 2021
        case ..<4_000_000_000:
            year = 2022
        case ..<6_000_000_000:
            year = 2023
        case ..<7_500_000_000:
            year = 2024
        case ..<9_000_000_000:
            year = 2025
        default:
            year = 2026
        }
        return "约 \(year) 年（按 TGID 估算）"
    }

    public var hidesSponsoredMessages: Bool {
        get {
            return self.boolValue(SwipeGramSettings.hidesSponsoredMessagesKey)
        }
        set {
            self.setBool(newValue, SwipeGramSettings.hidesSponsoredMessagesKey)
        }
    }

    public var showsUserIDInProfile: Bool {
        get {
            return self.boolValue(SwipeGramSettings.showsUserIDInProfileKey)
        }
        set {
            self.setBool(newValue, SwipeGramSettings.showsUserIDInProfileKey)
        }
    }

    public var showsUserDCInProfile: Bool {
        get {
            return self.boolValue(SwipeGramSettings.showsUserDCInProfileKey)
        }
        set {
            self.setBool(newValue, SwipeGramSettings.showsUserDCInProfileKey)
        }
    }

    public var showsRegistrationDateInProfile: Bool {
        get {
            return self.boolValue(SwipeGramSettings.showsRegistrationDateInProfileKey)
        }
        set {
            self.setBool(newValue, SwipeGramSettings.showsRegistrationDateInProfileKey)
        }
    }

    public var hidesPhoneNumberInSettings: Bool {
        get {
            return self.boolValue(SwipeGramSettings.hidesPhoneNumberInSettingsKey)
        }
        set {
            self.setBool(newValue, SwipeGramSettings.hidesPhoneNumberInSettingsKey)
        }
    }

    public var hiddenSettingsItems: Set<SwipeGramHiddenSettingsItem> {
        get {
            let defaults = UserDefaults.standard
            let key = self.scopedKey(SwipeGramSettings.hiddenSettingsItemsKey)
            let rawValues: [String]
            if let scoped = defaults.stringArray(forKey: key) {
                rawValues = scoped
            } else {
                rawValues = defaults.stringArray(forKey: SwipeGramSettings.hiddenSettingsItemsKey) ?? []
            }
            return Set(rawValues.compactMap { SwipeGramHiddenSettingsItem(rawValue: $0) })
        }
        set {
            UserDefaults.standard.set(newValue.map { $0.rawValue }, forKey: self.scopedKey(SwipeGramSettings.hiddenSettingsItemsKey))
            NotificationCenter.default.post(name: SwipeGramSettings.didChangeNotification, object: nil)
        }
    }

    public func isSettingsItemHidden(_ item: SwipeGramHiddenSettingsItem) -> Bool {
        return self.hiddenSettingsItems.contains(item)
    }

    public var blockedUserIds: [Int64] {
        get {
            let defaults = UserDefaults.standard
            let key = self.scopedKey(SwipeGramSettings.blockedUserIdsKey)
            let values: [NSNumber]
            if let scoped = defaults.array(forKey: key) as? [NSNumber] {
                values = scoped
            } else {
                values = defaults.array(forKey: SwipeGramSettings.blockedUserIdsKey) as? [NSNumber] ?? []
                if !values.isEmpty {
                    defaults.set(values, forKey: key)
                    SwipeGramSettings.sharedDefaults?.set(values, forKey: key)
                }
            }
            return values.map { $0.int64Value }
        }
        set {
            let numbers = newValue.map { NSNumber(value: $0) }
            let key = self.scopedKey(SwipeGramSettings.blockedUserIdsKey)
            UserDefaults.standard.set(numbers, forKey: key)
            SwipeGramSettings.sharedDefaults?.set(numbers, forKey: key)
            NotificationCenter.default.post(name: SwipeGramSettings.didChangeNotification, object: nil)
        }
    }

    public func isUserBlocked(_ userId: Int64) -> Bool {
        return self.blockedUserIds.contains(userId)
    }

    public func setUserBlocked(_ userId: Int64, blocked: Bool) {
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

    public var galleryPagingMode: SwipeGramGalleryPagingMode {
        get {
            let defaults = UserDefaults.standard
            let key = self.scopedKey(SwipeGramSettings.galleryPagingModeKey)
            if let raw = defaults.object(forKey: key) as? NSNumber, let value = SwipeGramGalleryPagingMode(rawValue: raw.intValue) {
                return value
            }
            if let raw = defaults.object(forKey: SwipeGramSettings.galleryPagingModeKey) as? NSNumber, let value = SwipeGramGalleryPagingMode(rawValue: raw.intValue) {
                return value
            }
            return .off
        }
        set {
            UserDefaults.standard.set(NSNumber(value: newValue.rawValue), forKey: self.scopedKey(SwipeGramSettings.galleryPagingModeKey))
            NotificationCenter.default.post(name: SwipeGramSettings.didChangeNotification, object: nil)
        }
    }

    public var isTripleTapForwardEnabled: Bool {
        get {
            return self.boolValue(SwipeGramSettings.tripleTapForwardKey)
        }
        set {
            self.setBool(newValue, SwipeGramSettings.tripleTapForwardKey)
        }
    }

    public var hidesVoiceButton: Bool {
        get {
            return self.boolValue(SwipeGramSettings.hidesVoiceButtonKey)
        }
        set {
            self.setBool(newValue, SwipeGramSettings.hidesVoiceButtonKey)
        }
    }

    public var isLowHeatModeEnabled: Bool {
        get {
            return self.boolValue(SwipeGramSettings.lowHeatModeKey)
        }
        set {
            self.setBool(newValue, SwipeGramSettings.lowHeatModeKey)
        }
    }
}
