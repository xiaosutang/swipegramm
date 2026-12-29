import Foundation

final class SwipeGramTabSettings {
    static let didChangeNotification = Notification.Name("SwipeGramTabSettingsDidChange")

    private static let showCallsKey = "SwipeGram.showCallsTab"
    private static let showNewsKey = "SwipeGram.showNewsTab"
    private static let showContactsKey = "SwipeGram.showContactsTab"

    private let accountId: Int64

    init(accountId: Int64) {
        self.accountId = accountId
    }

    private func scopedKey(_ base: String) -> String {
        return "\(base).account.\(self.accountId)"
    }

    private func boolValue(_ base: String, defaultValue: Bool) -> Bool {
        let defaults = UserDefaults.standard
        let key = self.scopedKey(base)
        if let value = defaults.object(forKey: key) as? NSNumber {
            return value.boolValue
        }
        if let value = defaults.object(forKey: base) as? NSNumber {
            return value.boolValue
        }
        return defaultValue
    }

    private func setBool(_ value: Bool, _ base: String) {
        UserDefaults.standard.set(value, forKey: self.scopedKey(base))
        NotificationCenter.default.post(name: SwipeGramTabSettings.didChangeNotification, object: nil)
    }

    var showCallsTab: Bool {
        get {
            return self.boolValue(SwipeGramTabSettings.showCallsKey, defaultValue: true)
        }
        set {
            self.setBool(newValue, SwipeGramTabSettings.showCallsKey)
        }
    }

    var showNewsTab: Bool {
        get {
            return self.boolValue(SwipeGramTabSettings.showNewsKey, defaultValue: true)
        }
        set {
            self.setBool(newValue, SwipeGramTabSettings.showNewsKey)
        }
    }

    var showContactsTab: Bool {
        get {
            return self.boolValue(SwipeGramTabSettings.showContactsKey, defaultValue: false)
        }
        set {
            self.setBool(newValue, SwipeGramTabSettings.showContactsKey)
        }
    }
}
