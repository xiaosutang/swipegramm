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

public final class SwipeGramSettings {
    public static let didChangeNotification = Notification.Name("SwipeGramSettings.didChangeNotification")

    private static let galleryPagingModeKey = "SwipeGram.galleryPagingMode"
    private static let tripleTapForwardKey = "SwipeGram.tripleTapForward"
    private static let hidesVoiceButtonKey = "SwipeGram.hideVoiceButton"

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
