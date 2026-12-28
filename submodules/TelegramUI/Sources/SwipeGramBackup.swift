import Foundation
import Postbox
import TelegramCore
import AccountContext

struct SwipeGramBackupAccountData: Codable {
    var likedVideos: [SwipeLikedVideoRef] = []
    var favoriteVideos: [SwipeFavoriteVideoRef] = []
    var watchedKeys: [String] = []
    var recentlyShownKeys: [String] = []
}

struct SwipeGramBackupSettingsData: Codable {
    var sourcePeerIds: [Int64] = []
    var showCallsTab: Bool?
    var showNewsTab: Bool?
    var showContactsTab: Bool?
    var galleryPagingMode: Int?
    var tripleTapForward: Bool?
}

struct SwipeGramBackupFile: Codable {
    static let currentVersion: Int = 1

    var version: Int
    var exportedAt: Double
    var settings: SwipeGramBackupSettingsData
    var accounts: [String: SwipeGramBackupAccountData]
}

struct SwipeGramBackupMergeResult {
    var mergedLikedCount: Int = 0
    var mergedFavoriteCount: Int = 0
    var accountCount: Int = 0
}

enum SwipeGramBackup {
    private static let maxWatchedKeys: Int = 500
    private static let maxRecentlyShownKeys: Int = 30

    private static func swipeGramDirectoryURL() -> URL? {
        guard let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else {
            return nil
        }
        let directory = base.appendingPathComponent("SwipeGram", isDirectory: true)
        if !FileManager.default.fileExists(atPath: directory.path) {
            try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true, attributes: nil)
        }
        return directory
    }

    private static func knownAccountIds(currentAccountId: Int64) -> [Int64] {
        var ids = Set<Int64>([currentAccountId])
        if let directory = SwipeGramBackup.swipeGramDirectoryURL(), let names = try? FileManager.default.contentsOfDirectory(atPath: directory.path) {
            for name in names {
                for prefix in ["swipe-liked-videos-", "swipe-favorites-"] {
                    if name.hasPrefix(prefix) && name.hasSuffix(".plist") {
                        let middle = String(name.dropFirst(prefix.count).dropLast(".plist".count))
                        if let id = Int64(middle) {
                            ids.insert(id)
                        }
                    }
                }
            }
        }
        return ids.sorted()
    }

    static func makeBackup(context: AccountContext) -> SwipeGramBackupFile {
        let currentAccountId = context.account.peerId.toInt64()
        let sourceStore = SwipeVideoSourceStore()
        let tabSettings = SwipeGramTabSettings()
        let settings = SwipeGramBackupSettingsData(
            sourcePeerIds: sourceStore.peerIds.map { $0.toInt64() },
            showCallsTab: tabSettings.showCallsTab,
            showNewsTab: tabSettings.showNewsTab,
            showContactsTab: tabSettings.showContactsTab,
            galleryPagingMode: SwipeGramSettings.galleryPagingMode.rawValue,
            tripleTapForward: SwipeGramSettings.isTripleTapForwardEnabled
        )
        var accounts: [String: SwipeGramBackupAccountData] = [:]
        let defaults = UserDefaults.standard
        for accountId in SwipeGramBackup.knownAccountIds(currentAccountId: currentAccountId) {
            let watchedKey = "SwipeVideoFeed.\(accountId).watchedKeys"
            let recentlyShownKey = "SwipeVideoFeed.\(accountId).recentlyShownKeys"
            accounts["\(accountId)"] = SwipeGramBackupAccountData(
                likedVideos: SwipeLikedVideoStore.loadItems(accountId: accountId),
                favoriteVideos: SwipeFavoriteStore.loadItems(accountId: accountId),
                watchedKeys: defaults.stringArray(forKey: watchedKey) ?? [],
                recentlyShownKeys: defaults.stringArray(forKey: recentlyShownKey) ?? []
            )
        }
        return SwipeGramBackupFile(
            version: SwipeGramBackupFile.currentVersion,
            exportedAt: Date().timeIntervalSince1970,
            settings: settings,
            accounts: accounts
        )
    }

    static func encode(_ backup: SwipeGramBackupFile) -> Data? {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try? encoder.encode(backup)
    }

    static func decode(_ data: Data) -> SwipeGramBackupFile? {
        guard let backup = try? JSONDecoder().decode(SwipeGramBackupFile.self, from: data) else {
            return nil
        }
        if backup.version < 1 || backup.version > SwipeGramBackupFile.currentVersion {
            return nil
        }
        return backup
    }

    private static func mergeStringArray(key: String, incoming: [String], limit: Int) {
        let defaults = UserDefaults.standard
        var existing = defaults.stringArray(forKey: key) ?? []
        var seen = Set(existing)
        for value in incoming {
            if seen.insert(value).inserted {
                existing.append(value)
            }
        }
        if existing.count > limit {
            existing = Array(existing.suffix(limit))
        }
        defaults.set(existing, forKey: key)
    }

    static func merge(backup: SwipeGramBackupFile, context: AccountContext) -> SwipeGramBackupMergeResult {
        var result = SwipeGramBackupMergeResult()

        let sourceStore = SwipeVideoSourceStore()
        sourceStore.add(backup.settings.sourcePeerIds.map { PeerId($0) })

        let tabSettings = SwipeGramTabSettings()
        if let value = backup.settings.showCallsTab {
            tabSettings.showCallsTab = value
        }
        if let value = backup.settings.showNewsTab {
            tabSettings.showNewsTab = value
        }
        if let value = backup.settings.showContactsTab {
            tabSettings.showContactsTab = value
        }
        if let rawMode = backup.settings.galleryPagingMode, let mode = SwipeGramGalleryPagingMode(rawValue: rawMode) {
            SwipeGramSettings.galleryPagingMode = mode
        }
        if let value = backup.settings.tripleTapForward {
            SwipeGramSettings.isTripleTapForwardEnabled = value
        }

        for (accountKey, accountData) in backup.accounts {
            guard let accountId = Int64(accountKey) else {
                continue
            }
            result.accountCount += 1

            var likedByKey: [String: SwipeLikedVideoRef] = [:]
            var likedOrder: [String] = []
            for item in SwipeLikedVideoStore.loadItems(accountId: accountId) {
                if likedByKey[item.key] == nil {
                    likedOrder.append(item.key)
                }
                likedByKey[item.key] = item
            }
            for item in accountData.likedVideos {
                if let existing = likedByKey[item.key] {
                    if item.likedAt > existing.likedAt {
                        likedByKey[item.key] = item
                    }
                } else {
                    likedByKey[item.key] = item
                    likedOrder.append(item.key)
                }
            }
            let mergedLiked = likedOrder.compactMap { likedByKey[$0] }
            SwipeLikedVideoStore.saveItems(mergedLiked, accountId: accountId)
            result.mergedLikedCount += accountData.likedVideos.count

            var favoriteByKey: [String: SwipeFavoriteVideoRef] = [:]
            var favoriteOrder: [String] = []
            for item in SwipeFavoriteStore.loadItems(accountId: accountId) {
                if favoriteByKey[item.key] == nil {
                    favoriteOrder.append(item.key)
                }
                favoriteByKey[item.key] = item
            }
            for item in accountData.favoriteVideos {
                if let existing = favoriteByKey[item.key] {
                    if item.favoritedAt > existing.favoritedAt {
                        favoriteByKey[item.key] = item
                    }
                } else {
                    favoriteByKey[item.key] = item
                    favoriteOrder.append(item.key)
                }
            }
            let mergedFavorites = favoriteOrder.compactMap { favoriteByKey[$0] }
            SwipeFavoriteStore.saveItems(mergedFavorites, accountId: accountId)
            result.mergedFavoriteCount += accountData.favoriteVideos.count

            SwipeGramBackup.mergeStringArray(
                key: "SwipeVideoFeed.\(accountId).watchedKeys",
                incoming: accountData.watchedKeys,
                limit: SwipeGramBackup.maxWatchedKeys
            )
            SwipeGramBackup.mergeStringArray(
                key: "SwipeVideoFeed.\(accountId).recentlyShownKeys",
                incoming: accountData.recentlyShownKeys,
                limit: SwipeGramBackup.maxRecentlyShownKeys
            )
        }

        return result
    }
}
