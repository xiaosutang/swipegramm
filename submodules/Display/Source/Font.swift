import Foundation
import UIKit
import CoreText

public struct Font {
    public enum Design {
        case regular
        case serif
        case monospace
        case round
        case camera
        
        var key: String {
            switch self {
            case .regular:
                return "regular"
            case .serif:
                return "serif"
            case .monospace:
                return "monospace"
            case .round:
                return "round"
            case .camera:
                return "camera"
            }
        }
    }
    
    public struct Traits: OptionSet {
        public var rawValue: Int32
        
        public init(rawValue: Int32) {
            self.rawValue = rawValue
        }
        
        public init() {
            self.rawValue = 0
        }
        
        public static let italic = Traits(rawValue: 1 << 0)
        public static let monospacedNumbers = Traits(rawValue: 1 << 1)
        public static let alternateDollarSign = Traits(rawValue: 1 << 2)
    }
    
    public enum Width {
        case standard
        case condensed
        case compressed
        case expanded
        
        @available(iOS 16.0, *)
        var width: UIFont.Width {
            switch self {
            case .standard:
                return .standard
            case .condensed:
                return .condensed
            case .compressed:
                return .compressed
            case .expanded:
                return .expanded
            }
        }
        
        var key: String {
            switch self {
            case .standard:
                return "standard"
            case .condensed:
                return "condensed"
            case .compressed:
                return "compressed"
            case .expanded:
                return "expanded"
            }
        }
    }
    
    public enum Weight {
        case regular
        case thin
        case light
        case medium
        case semibold
        case bold
        case heavy
        
        var isBold: Bool {
            switch self {
                case .medium, .semibold, .bold, .heavy:
                    return true
                default:
                    return false
            }
        }
        
        var weight: UIFont.Weight {
            switch self {
                case .thin:
                    return .thin
                case .light:
                    return .light
                case .medium:
                    return .medium
                case .semibold:
                    return .semibold
                case .bold:
                    return .bold
                case .heavy:
                    return .heavy
                default:
                    return .regular
            }
        }
        
        var key: String {
            switch self {
            case .regular:
                return "regular"
            case .thin:
                return "thin"
            case .light:
                return "light"
            case .medium:
                return "medium"
            case .semibold:
                return "semibold"
            case .bold:
                return "bold"
            case .heavy:
                return "heavy"
            }
        }

        var faceScore: Int {
            switch self {
            case .thin:
                return 1
            case .light:
                return 2
            case .regular:
                return 3
            case .medium:
                return 4
            case .semibold:
                return 5
            case .bold:
                return 6
            case .heavy:
                return 7
            }
        }
    }
    
    private final class Cache {
        private var lock: pthread_rwlock_t
        private var fonts: [String: UIFont] = [:]
        
        init() {
            self.lock = pthread_rwlock_t()
            let status = pthread_rwlock_init(&self.lock, nil)
            assert(status == 0)
        }
        
        func get(_ key: String) -> UIFont? {
            let font: UIFont?
            pthread_rwlock_rdlock(&self.lock)
            font = self.fonts[key]
            pthread_rwlock_unlock(&self.lock)
            return font
        }
        
        func set(_ font: UIFont, key: String) {
            pthread_rwlock_wrlock(&self.lock)
            self.fonts[key] = font
            pthread_rwlock_unlock(&self.lock)
        }
        
        func removeAll() {
            pthread_rwlock_wrlock(&self.lock)
            self.fonts.removeAll()
            pthread_rwlock_unlock(&self.lock)
        }
    }

    private static let cache = Cache()
    
    private static let customFontLock = NSLock()
    private static var customFontDescriptor: UIFontDescriptor?
    private static var customFontIdentifier: String = ""
    private static var customFontFamilyName: String?
    private static var customFontFaceNames: [String] = []
    
    public static func setCustomFont(name: String?) {
        var descriptor: UIFontDescriptor?
        var identifier = ""
        var familyName: String?
        var faceNames: [String] = []
        if let name, !name.isEmpty, let font = UIFont(name: name, size: 17.0) {
            descriptor = font.fontDescriptor
            identifier = name
            familyName = font.familyName
            if let familyName, !familyName.isEmpty {
                faceNames = UIFont.fontNames(forFamilyName: familyName)
            }
        }
        customFontLock.lock()
        customFontDescriptor = descriptor
        customFontIdentifier = identifier
        customFontFamilyName = familyName
        customFontFaceNames = faceNames
        customFontLock.unlock()
        cache.removeAll()
    }
    
    private static func customFontSnapshot() -> (UIFontDescriptor, String, String?, [String])? {
        customFontLock.lock()
        defer {
            customFontLock.unlock()
        }
        if let descriptor = customFontDescriptor {
            return (descriptor, customFontIdentifier, customFontFamilyName, customFontFaceNames)
        }
        return nil
    }
    
    private static var hasCustomFont: Bool {
        customFontLock.lock()
        defer {
            customFontLock.unlock()
        }
        return customFontDescriptor != nil
    }

    private static func faceWeightScore(_ name: String) -> Int {
        let lower = name.lowercased()
        if lower.contains("extrabold") || lower.contains("ultrabold") || lower.contains("heavy") || lower.contains("black") {
            return 7
        }
        if lower.contains("semibold") || lower.contains("demibold") {
            return 5
        }
        if lower.contains("bold") {
            return 6
        }
        if lower.contains("medium") {
            return 4
        }
        if lower.contains("light") {
            return 2
        }
        if lower.contains("thin") || lower.contains("hairline") || lower.contains("ultralight") {
            return 1
        }
        if lower.contains("regular") || lower.contains("normal") || lower.contains("book") || lower.contains("roman") || lower.contains("text") {
            return 3
        }
        return 3
    }

    private static func faceIsItalic(_ name: String) -> Bool {
        let lower = name.lowercased()
        return lower.contains("italic") || lower.contains("oblique")
    }

    private static func faceWidthScore(_ name: String) -> Int {
        let lower = name.lowercased()
        if lower.contains("expanded") || lower.contains("extended") {
            return 1
        }
        if lower.contains("condensed") || lower.contains("compressed") || lower.contains("narrow") {
            return -1
        }
        return 0
    }

    private static func bestCustomFontFace(faceNames: [String], weight: Weight, width: Width, traits: Traits) -> (name: String, isItalic: Bool)? {
        guard !faceNames.isEmpty else {
            return nil
        }
        let wantsItalic = traits.contains(.italic)
        let targetWeight = weight.faceScore
        let targetWidth: Int
        switch width {
        case .standard:
            targetWidth = 0
        case .condensed, .compressed:
            targetWidth = -1
        case .expanded:
            targetWidth = 1
        }
        var bestName: String?
        var bestIsItalic = false
        var bestScore = Int.max
        for name in faceNames {
            let isItalic = faceIsItalic(name)
            var score = abs(faceWeightScore(name) - targetWeight)
            if isItalic != wantsItalic {
                score += wantsItalic ? 6 : 4
            }
            let faceWidth = faceWidthScore(name)
            if faceWidth != targetWidth {
                score += 2
            }
            if score < bestScore {
                bestScore = score
                bestName = name
                bestIsItalic = isItalic
            }
        }
        if let bestName {
            return (bestName, bestIsItalic)
        }
        return nil
    }
    
    private static func customFont(size: CGFloat, design: Design, weight: Weight, width: Width, traits: Traits) -> UIFont? {
        guard design != .camera, let (baseDescriptor, _, _, faceNames) = customFontSnapshot() else {
            return nil
        }
        var descriptor = baseDescriptor
        var usedFace = false
        if let face = bestCustomFontFace(faceNames: faceNames, weight: weight, width: width, traits: traits), let faceFont = UIFont(name: face.name, size: 17.0) {
            descriptor = faceFont.fontDescriptor
            usedFace = true
            if traits.contains(.italic) && !face.isItalic {
                if let updated = descriptor.withSymbolicTraits(descriptor.symbolicTraits.union(.traitItalic)) {
                    descriptor = updated
                }
            }
        } else {
            var symbolicTraits = descriptor.symbolicTraits
            if traits.contains(.italic) {
                symbolicTraits.insert(.traitItalic)
            }
            if weight.isBold {
                symbolicTraits.insert(.traitBold)
            }
            if let updated = descriptor.withSymbolicTraits(symbolicTraits) {
                descriptor = updated
            }
        }
        var attributes: [UIFontDescriptor.AttributeName: Any] = [:]
        attributes[UIFontDescriptor.AttributeName.cascadeList] = [UIFont.systemFont(ofSize: size, weight: weight.weight).fontDescriptor]
        var featureSettings: [[String: Any]] = []
        if traits.contains(.monospacedNumbers) {
            featureSettings.append([
                UIFontDescriptor.FeatureKey.type.rawValue: kNumberSpacingType,
                UIFontDescriptor.FeatureKey.selector.rawValue: kMonospacedNumbersSelector
            ])
        }
        if traits.contains(.alternateDollarSign) {
            featureSettings.append([
                kCTFontOpenTypeFeatureTag as String: "cv09",
                kCTFontOpenTypeFeatureValue as String: 1
            ])
        }
        if !featureSettings.isEmpty {
            attributes[.featureSettings] = featureSettings
        }
        if !usedFace {
            var traitAttributes: [UIFontDescriptor.TraitKey: Any] = [:]
            if #available(iOS 14.0, *), weight != .regular {
                traitAttributes[.weight] = weight.weight
            }
            if #available(iOS 16.0, *), width != .standard {
                traitAttributes[.width] = width.width
            }
            if !traitAttributes.isEmpty {
                attributes[.traits] = traitAttributes
            }
        }
        if !attributes.isEmpty {
            descriptor = descriptor.addingAttributes(attributes)
        }
        return UIFont(descriptor: descriptor, size: size)
    }
    
    public static func with(size: CGFloat, design: Design = .regular, weight: Weight = .regular, width: Width = .standard, traits: Traits = []) -> UIFont {
        let customFontSnapshot = self.customFontSnapshot()
        let key = "\(size)_\(design.key)_\(weight.key)_\(width.key)_\(traits.rawValue)_\(customFontSnapshot?.1 ?? "")"
        
        if let cachedFont = self.cache.get(key) {
            return cachedFont
        }
        if let resolvedCustomFont = self.customFont(size: size, design: design, weight: weight, width: width, traits: traits) {
            self.cache.set(resolvedCustomFont, key: key)
            return resolvedCustomFont
        }
        if #available(iOS 13.0, *), design != .camera {
            let descriptor: UIFontDescriptor
            if #available(iOS 14.0, *) {
                descriptor = UIFont.systemFont(ofSize: size).fontDescriptor
            } else {
                descriptor = UIFont.systemFont(ofSize: size, weight: weight.weight).fontDescriptor
            }

            var symbolicTraits = descriptor.symbolicTraits
            if traits.contains(.italic) {
                symbolicTraits.insert(.traitItalic)
            }
            var updatedDescriptor: UIFontDescriptor? = descriptor.withSymbolicTraits(symbolicTraits)
            var featureSettings: [[String: Any]] = []
            if traits.contains(.monospacedNumbers) {
                featureSettings.append([
                    UIFontDescriptor.FeatureKey.type.rawValue: kNumberSpacingType,
                    UIFontDescriptor.FeatureKey.selector.rawValue: kMonospacedNumbersSelector
                ])
            }
            if traits.contains(.alternateDollarSign) {
                featureSettings.append([
                    kCTFontOpenTypeFeatureTag as String: "cv09",
                    kCTFontOpenTypeFeatureValue as String: 1
                ])
            }
            if !featureSettings.isEmpty {
                updatedDescriptor = updatedDescriptor?.addingAttributes([
                    UIFontDescriptor.AttributeName.featureSettings: featureSettings
                ])
            }
            switch design {
                case .serif:
                    updatedDescriptor = updatedDescriptor?.withDesign(.serif)
                case .monospace:
                    updatedDescriptor = updatedDescriptor?.withDesign(.monospaced)
                case .round:
                    updatedDescriptor = updatedDescriptor?.withDesign(.rounded)
                default:
                    updatedDescriptor = updatedDescriptor?.withDesign(.default)
            }
            if #available(iOS 14.0, *) {
                if weight != .regular {
                    updatedDescriptor = updatedDescriptor?.addingAttributes([
                        UIFontDescriptor.AttributeName.traits: [UIFontDescriptor.TraitKey.weight: weight.weight]
                    ])
                }
            }
            if #available(iOS 16.0, *) {
                if width != .standard {
                    updatedDescriptor = updatedDescriptor?.addingAttributes([
                        UIFontDescriptor.AttributeName.traits: [UIFontDescriptor.TraitKey.width: width.width]
                    ])
                }
            }
            
            let font: UIFont
            if let updatedDescriptor = updatedDescriptor {
                font = UIFont(descriptor: updatedDescriptor, size: size)
            } else {
                font = UIFont(descriptor: descriptor, size: size)
            }
            
            self.cache.set(font, key: key)
            
            return font
        } else {
            let font: UIFont
            switch design {
                case .regular, .round:
                    if traits.contains(.italic) {
                        if let descriptor = UIFont.systemFont(ofSize: size, weight: weight.weight).fontDescriptor.withSymbolicTraits([.traitItalic]) {
                            font = UIFont(descriptor: descriptor, size: size)
                        } else {
                            font = UIFont.italicSystemFont(ofSize: size)
                        }
                    } else {
                        return UIFont.systemFont(ofSize: size, weight: weight.weight)
                    }
                case .serif:
                    if weight.isBold && traits.contains(.italic) {
                        font = UIFont(name: "Georgia-BoldItalic", size: size - 1.0) ?? UIFont.systemFont(ofSize: size)
                    } else if weight.isBold {
                        font = UIFont(name: "Georgia-Bold", size: size - 1.0) ?? UIFont.systemFont(ofSize: size)
                    } else if traits.contains(.italic) {
                        font = UIFont(name: "Georgia-Italic", size: size - 1.0) ?? UIFont.systemFont(ofSize: size)
                    } else {
                        font = UIFont(name: "Georgia", size: size - 1.0) ?? UIFont.systemFont(ofSize: size)
                    }
                case .monospace:
                    if weight.isBold && traits.contains(.italic) {
                        font = UIFont(name: "Menlo-BoldItalic", size: size - 1.0) ?? UIFont.systemFont(ofSize: size)
                    } else if weight.isBold {
                        font = UIFont(name: "Menlo-Bold", size: size - 1.0) ?? UIFont.systemFont(ofSize: size)
                    } else if traits.contains(.italic) {
                        font = UIFont(name: "Menlo-Italic", size: size - 1.0) ?? UIFont.systemFont(ofSize: size)
                    } else {
                        font = UIFont(name: "Menlo", size: size - 1.0) ?? UIFont.systemFont(ofSize: size)
                    }
                case .camera:
                    func encodeText(string: String, key: Int16) -> String {
                        let nsString = string as NSString
                        let result = NSMutableString()
                        for i in 0 ..< nsString.length {
                            var c: unichar = nsString.character(at: i)
                            c = unichar(Int16(c) + key)
                            result.append(NSString(characters: &c, length: 1) as String)
                        }
                        return result as String
                    }
                    if case .semibold = weight {
                        font = UIFont(name: encodeText(string: "TGDbnfsb.Tfnjcpme", key: -1), size: size) ?? UIFont.systemFont(ofSize: size, weight: weight.weight)
                    } else {
                        font = UIFont(name: encodeText(string: "TGDbnfsb.Sfhvmbs", key: -1), size: size) ?? UIFont.systemFont(ofSize: size, weight: weight.weight)
                    }
            }
            
            self.cache.set(font, key: key)
            
            return font
        }
    }
    
    public static func regular(_ size: CGFloat) -> UIFont {
        if self.hasCustomFont {
            return self.with(size: size, design: .regular, weight: .regular, traits: [])
        }
        return UIFont.systemFont(ofSize: size)
    }
    
    public static func medium(_ size: CGFloat) -> UIFont {
        if self.hasCustomFont {
            return self.with(size: size, design: .regular, weight: .medium, traits: [])
        }
        return UIFont.systemFont(ofSize: size, weight: UIFont.Weight.medium)
    }
    
    public static func semibold(_ size: CGFloat) -> UIFont {
        if self.hasCustomFont {
            return self.with(size: size, design: .regular, weight: .semibold, traits: [])
        }
        return UIFont.systemFont(ofSize: size, weight: UIFont.Weight.semibold)
    }
    
    public static func bold(_ size: CGFloat) -> UIFont {
        if self.hasCustomFont {
            return self.with(size: size, design: .regular, weight: .bold, traits: [])
        }
        if #available(iOS 8.2, *) {
            return UIFont.boldSystemFont(ofSize: size)
        } else {
            return CTFontCreateWithName("HelveticaNeue-Bold" as CFString, size, nil)
        }
    }
    
    public static func heavy(_ size: CGFloat) -> UIFont {
        return self.with(size: size, design: .regular, weight: .heavy, traits: [])
    }
    
    public static func light(_ size: CGFloat) -> UIFont {
        if self.hasCustomFont {
            return self.with(size: size, design: .regular, weight: .light, traits: [])
        }
        return UIFont.systemFont(ofSize: size, weight: UIFont.Weight.light)
    }
    
    public static func semiboldItalic(_ size: CGFloat) -> UIFont {
        if self.hasCustomFont {
            return self.with(size: size, design: .regular, weight: .semibold, traits: [.italic])
        }
        if let descriptor = UIFont.systemFont(ofSize: size).fontDescriptor.withSymbolicTraits([.traitBold, .traitItalic]) {
            return UIFont(descriptor: descriptor, size: size)
        } else {
            return UIFont.italicSystemFont(ofSize: size)
        }
    }
    
    public static func mediumItalic(_ size: CGFloat) -> UIFont {
        if self.hasCustomFont {
            return self.with(size: size, design: .regular, weight: .medium, traits: [.italic])
        }
        if let descriptor = UIFont.systemFont(ofSize: size, weight: .medium).fontDescriptor.withSymbolicTraits([.traitItalic]) {
            return UIFont(descriptor: descriptor, size: size)
        } else {
            return UIFont.italicSystemFont(ofSize: size)
        }
    }
    
    public static func monospace(_ size: CGFloat) -> UIFont {
        if self.hasCustomFont {
            return self.with(size: size, design: .monospace, weight: .regular, traits: [.monospacedNumbers])
        }
        return UIFont(name: "Menlo-Regular", size: size - 1.0) ?? UIFont.systemFont(ofSize: size)
    }
    
    public static func semiboldMonospace(_ size: CGFloat) -> UIFont {
        if self.hasCustomFont {
            return self.with(size: size, design: .monospace, weight: .semibold, traits: [.monospacedNumbers])
        }
        return UIFont(name: "Menlo-Bold", size: size - 1.0) ?? UIFont.systemFont(ofSize: size)
    }
    
    public static func italicMonospace(_ size: CGFloat) -> UIFont {
        if self.hasCustomFont {
            return self.with(size: size, design: .monospace, weight: .regular, traits: [.italic, .monospacedNumbers])
        }
        return UIFont(name: "Menlo-Italic", size: size - 1.0) ?? UIFont.systemFont(ofSize: size)
    }
    
    public static func semiboldItalicMonospace(_ size: CGFloat) -> UIFont {
        if self.hasCustomFont {
            return self.with(size: size, design: .monospace, weight: .semibold, traits: [.italic, .monospacedNumbers])
        }
        return UIFont(name: "Menlo-BoldItalic", size: size - 1.0) ?? UIFont.systemFont(ofSize: size)
    }
    
    public static func italic(_ size: CGFloat) -> UIFont {
        if self.hasCustomFont {
            return self.with(size: size, design: .regular, weight: .regular, traits: [.italic])
        }
        return UIFont.italicSystemFont(ofSize: size)
    }
}

public extension NSAttributedString {
    convenience init(string: String, font: UIFont? = nil, textColor: UIColor = UIColor.black, paragraphAlignment: NSTextAlignment? = nil) {
        var attributes: [NSAttributedString.Key: AnyObject] = [:]
        if let font = font {
            attributes[NSAttributedString.Key.font] = font
        }
        attributes[NSAttributedString.Key.foregroundColor] = textColor
        if let paragraphAlignment = paragraphAlignment {
            let paragraphStyle = NSMutableParagraphStyle()
            paragraphStyle.alignment = paragraphAlignment
            attributes[NSAttributedString.Key.paragraphStyle] = paragraphStyle
        }
        self.init(string: string, attributes: attributes)
    }
}
