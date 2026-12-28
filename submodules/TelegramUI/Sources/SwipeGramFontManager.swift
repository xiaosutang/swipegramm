import Foundation
import UIKit
import CoreText
import Display

struct SwipeGramFontRecord: Codable, Equatable {
    var fileName: String
    var postScriptName: String
    var displayName: String
}

enum SwipeGramFontImportError: LocalizedError {
    case unsupportedFile
    case registerFailed
    case noFontFound

    var errorDescription: String? {
        switch self {
        case .unsupportedFile:
            return "只支持 .ttf、.otf 或 .ttc 字体文件。"
        case .registerFailed:
            return "字体文件无法注册，可能已损坏或格式不受支持。"
        case .noFontFound:
            return "字体文件中没有找到可用字体。"
        }
    }
}

final class SwipeGramFontManager {
    static let didChangeNotification = Notification.Name("SwipeGramFontManager.didChangeNotification")

    private static let recordsKey = "SwipeGram.customFonts"
    private static let activeFontKey = "SwipeGram.activeCustomFont"

    static let supportedExtensions: [String] = ["ttf", "otf", "ttc"]

    static func fontsDirectoryURL() -> URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first ?? FileManager.default.temporaryDirectory
        let directory = base.appendingPathComponent("SwipeGram", isDirectory: true).appendingPathComponent("Fonts", isDirectory: true)
        if !FileManager.default.fileExists(atPath: directory.path) {
            try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true, attributes: nil)
        }
        return directory
    }

    static func fontURL(for fileName: String) -> URL {
        return self.fontsDirectoryURL().appendingPathComponent(fileName)
    }

    static func loadRecords() -> [SwipeGramFontRecord] {
        guard let data = UserDefaults.standard.data(forKey: self.recordsKey), let records = try? JSONDecoder().decode([SwipeGramFontRecord].self, from: data) else {
            return []
        }
        return records
    }

    static func saveRecords(_ records: [SwipeGramFontRecord]) {
        if let data = try? JSONEncoder().encode(records) {
            UserDefaults.standard.set(data, forKey: self.recordsKey)
        }
    }

    static var activeFontFileName: String? {
        get {
            guard let value = UserDefaults.standard.string(forKey: self.activeFontKey), !value.isEmpty else {
                return nil
            }
            return value
        }
        set {
            UserDefaults.standard.set(newValue ?? "", forKey: self.activeFontKey)
        }
    }

    static var activeFontRecord: SwipeGramFontRecord? {
        guard let active = self.activeFontFileName else {
            return nil
        }
        return self.loadRecords().first(where: { $0.fileName == active })
    }

    @discardableResult
    static func registerFont(at url: URL) -> [CTFontDescriptor] {
        guard FileManager.default.fileExists(atPath: url.path) else {
            return []
        }
        var error: Unmanaged<CFError>?
        let _ = CTFontManagerRegisterFontsForURL(url as CFURL, .process, &error)
        let descriptors = (CTFontManagerCreateFontDescriptorsFromURL(url as CFURL) as? [CTFontDescriptor]) ?? []
        return descriptors
    }

    private static func postScriptName(for descriptor: CTFontDescriptor) -> String? {
        return CTFontDescriptorCopyAttribute(descriptor, kCTFontNameAttribute) as? String
    }

    private static func displayName(for descriptor: CTFontDescriptor, fallback: String) -> String {
        if let family = CTFontDescriptorCopyAttribute(descriptor, kCTFontFamilyNameAttribute) as? String, !family.isEmpty {
            return family
        }
        return fallback
    }

    private static func baseDescriptor(from descriptors: [CTFontDescriptor]) -> CTFontDescriptor? {
        for descriptor in descriptors {
            if let style = CTFontDescriptorCopyAttribute(descriptor, kCTFontStyleNameAttribute) as? String {
                let lower = style.lowercased()
                if lower.contains("regular") || lower.contains("book") || lower.contains("roman") || lower.contains("normal") {
                    return descriptor
                }
            }
        }
        return descriptors.first
    }

    static func importFont(from sourceURL: URL) throws -> SwipeGramFontRecord {
        let didAccess = sourceURL.startAccessingSecurityScopedResource()
        defer {
            if didAccess {
                sourceURL.stopAccessingSecurityScopedResource()
            }
        }

        let ext = sourceURL.pathExtension.lowercased()
        guard self.supportedExtensions.contains(ext) else {
            throw SwipeGramFontImportError.unsupportedFile
        }

        let directory = self.fontsDirectoryURL()
        let rawBase = sourceURL.deletingPathExtension().lastPathComponent
        let safeBase = rawBase.replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: ":", with: "_")
        var fileName = "\(safeBase).\(ext)"
        var suffix = 1
        while FileManager.default.fileExists(atPath: directory.appendingPathComponent(fileName).path) {
            fileName = "\(safeBase)-\(suffix).\(ext)"
            suffix += 1
        }
        let destination = directory.appendingPathComponent(fileName)
        try FileManager.default.copyItem(at: sourceURL, to: destination)

        let descriptors = self.registerFont(at: destination)
        guard !descriptors.isEmpty else {
            try? FileManager.default.removeItem(at: destination)
            throw SwipeGramFontImportError.registerFailed
        }
        guard let descriptor = self.baseDescriptor(from: descriptors), let postScriptName = self.postScriptName(for: descriptor) else {
            try? FileManager.default.removeItem(at: destination)
            throw SwipeGramFontImportError.noFontFound
        }

        let record = SwipeGramFontRecord(
            fileName: fileName,
            postScriptName: postScriptName,
            displayName: self.displayName(for: descriptor, fallback: rawBase)
        )
        var records = self.loadRecords()
        records.append(record)
        self.saveRecords(records)
        return record
    }

    @discardableResult
    static func registerStoredFonts() -> [SwipeGramFontRecord] {
        let records = self.loadRecords()
        var valid: [SwipeGramFontRecord] = []
        var changed = false
        for var record in records {
            let url = self.fontURL(for: record.fileName)
            let descriptors = self.registerFont(at: url)
            guard !descriptors.isEmpty else {
                changed = true
                continue
            }
            if record.postScriptName.isEmpty, let descriptor = self.baseDescriptor(from: descriptors), let name = self.postScriptName(for: descriptor) {
                record.postScriptName = name
                changed = true
            }
            valid.append(record)
        }
        if changed || valid.count != records.count {
            self.saveRecords(valid)
        }
        return valid
    }

    static func activateStoredFontIfNeeded() {
        let records = self.registerStoredFonts()
        guard let active = self.activeFontFileName, let record = records.first(where: { $0.fileName == active }) else {
            Font.setCustomFont(name: nil)
            return
        }
        Font.setCustomFont(name: record.postScriptName)
    }

    static func setActiveFont(fileName: String?) {
        if let fileName, let record = self.loadRecords().first(where: { $0.fileName == fileName }) {
            let _ = self.registerFont(at: self.fontURL(for: record.fileName))
            self.activeFontFileName = fileName
            Font.setCustomFont(name: record.postScriptName)
        } else {
            self.activeFontFileName = nil
            Font.setCustomFont(name: nil)
        }
        NotificationCenter.default.post(name: self.didChangeNotification, object: nil)
    }

    static func removeFont(fileName: String) {
        let url = self.fontURL(for: fileName)
        if self.activeFontFileName == fileName {
            self.activeFontFileName = nil
            Font.setCustomFont(name: nil)
        }
        var records = self.loadRecords()
        records.removeAll(where: { $0.fileName == fileName })
        self.saveRecords(records)
        try? FileManager.default.removeItem(at: url)
        NotificationCenter.default.post(name: self.didChangeNotification, object: nil)
    }

    static func readFontData(for record: SwipeGramFontRecord) -> Data? {
        return try? Data(contentsOf: self.fontURL(for: record.fileName))
    }

    static func restoreFont(record: SwipeGramFontRecord, data: Data) -> Bool {
        let url = self.fontURL(for: record.fileName)
        if !FileManager.default.fileExists(atPath: url.path) {
            do {
                try data.write(to: url, options: .atomic)
            } catch {
                return false
            }
        }
        return !self.registerFont(at: url).isEmpty
    }

    static func mergeRecords(_ incoming: [SwipeGramFontRecord]) {
        var records = self.loadRecords()
        var existing = Set(records.map { $0.fileName })
        for record in incoming {
            if existing.insert(record.fileName).inserted {
                records.append(record)
            }
        }
        self.saveRecords(records)
    }
}