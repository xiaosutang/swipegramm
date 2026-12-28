import Foundation

final class SwipeGramTabSettings {
    static let didChangeNotification = Notification.Name("SwipeGramTabSettingsDidChange")

    private static let showCallsKey = "SwipeGram.showCallsTab"
    private static let showNewsKey = "SwipeGram.showNewsTab"
    private static let showContactsKey = "SwipeGram.showContactsTab"

    var showCallsTab: Bool {
        get {
            if UserDefaults.standard.object(forKey: SwipeGramTabSettings.showCallsKey) == nil {
                return true
            }
            return UserDefaults.standard.bool(forKey: SwipeGramTabSettings.showCallsKey)
        }
        set {
            UserDefaults.standard.set(newValue, forKey: SwipeGramTabSettings.showCallsKey)
            NotificationCenter.default.post(name: SwipeGramTabSettings.didChangeNotification, object: nil)
        }
    }

    var showNewsTab: Bool {
        get {
            if UserDefaults.standard.object(forKey: SwipeGramTabSettings.showNewsKey) == nil {
                return true
            }
            return UserDefaults.standard.bool(forKey: SwipeGramTabSettings.showNewsKey)
        }
        set {
            UserDefaults.standard.set(newValue, forKey: SwipeGramTabSettings.showNewsKey)
            NotificationCenter.default.post(name: SwipeGramTabSettings.didChangeNotification, object: nil)
        }
    }

    var showContactsTab: Bool {
        get {
            return UserDefaults.standard.bool(forKey: SwipeGramTabSettings.showContactsKey)
        }
        set {
            UserDefaults.standard.set(newValue, forKey: SwipeGramTabSettings.showContactsKey)
            NotificationCenter.default.post(name: SwipeGramTabSettings.didChangeNotification, object: nil)
        }
    }
}
