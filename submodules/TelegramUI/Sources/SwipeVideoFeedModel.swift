import Foundation
import Postbox
import TelegramCore
import SwiftSignalKit
import AccountContext
import TelegramPresentationData
import LocalizedPeerData

struct SwipeVideoItem {
    let message: Message
    let file: TelegramMediaFile
    let peerId: PeerId
    let sourceTitle: String
    let caption: String
    let messageId: MessageId
    let index: MessageIndex
}

func swipeVideoFileForMessage(_ message: Message) -> TelegramMediaFile? {
    for media in message.effectiveMedia {
        if let file = media as? TelegramMediaFile {
            if file.isVideo && !file.isAnimated && !file.isSticker && !file.isAnimatedSticker && !file.isInstantVideo {
                return file
            }
        }
    }
    return nil
}

final class SwipeVideoSourceStore {
    private static let legacyDefaultsKey = "SwipeVideoFeed.sourcePeerIds"
    private static func defaultsKey(accountId: Int64) -> String {
        return "SwipeVideoFeed.sourcePeerIds.account.\(accountId)"
    }

    private let accountId: Int64
    private(set) var peerIds: [EnginePeer.Id]

    init(accountId: Int64) {
        self.accountId = accountId
        let defaults = UserDefaults.standard
        let stored: [NSNumber]
        if let scoped = defaults.array(forKey: SwipeVideoSourceStore.defaultsKey(accountId: accountId)) as? [NSNumber] {
            stored = scoped
        } else {
            stored = defaults.array(forKey: SwipeVideoSourceStore.legacyDefaultsKey) as? [NSNumber] ?? []
        }
        var result: [EnginePeer.Id] = []
        var seen = Set<EnginePeer.Id>()
        for number in stored {
            let peerId = PeerId(number.int64Value)
            if seen.insert(peerId).inserted {
                result.append(peerId)
            }
        }
        self.peerIds = result
    }

    func add(_ ids: [EnginePeer.Id]) {
        var seen = Set(self.peerIds)
        var updated = self.peerIds
        for id in ids {
            if seen.insert(id).inserted {
                updated.append(id)
            }
        }
        self.setPeerIds(updated)
    }

    func remove(_ id: EnginePeer.Id) {
        self.setPeerIds(self.peerIds.filter { $0 != id })
    }

    private func setPeerIds(_ ids: [EnginePeer.Id]) {
        self.peerIds = ids
        UserDefaults.standard.set(ids.map { NSNumber(value: $0.toInt64()) }, forKey: SwipeVideoSourceStore.defaultsKey(accountId: self.accountId))
    }
}

struct SwipeLikedVideoRef: Codable {
    let peerId: Int64
    let namespace: Int32
    let messageId: Int32
    let timestamp: Int32
    let fileId: Int64
    let width: Int32
    let height: Int32
    let sourceTitle: String
    let likedAt: Double

    var peer: PeerId {
        return PeerId(self.peerId)
    }

    var id: MessageId {
        return MessageId(peerId: PeerId(self.peerId), namespace: self.namespace, id: self.messageId)
    }

    var key: String {
        return "\(self.peerId):\(self.namespace):\(self.messageId)"
    }
}

struct SwipeLikedMonthGroup {
    let monthStart: Date
    let title: String
    let items: [SwipeLikedVideoRef]
}

final class SwipeLikedVideoStore {
    private let fileURL: URL?
    private(set) var items: [SwipeLikedVideoRef] = []

    init(context: AccountContext) {
        let accountId = context.account.peerId.toInt64()
        self.fileURL = SwipeLikedVideoStore.makeFileURL(accountId: accountId)
        self.load()
    }

    static func makeFileURL(accountId: Int64) -> URL? {
        guard let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else {
            return nil
        }
        let directory = base.appendingPathComponent("SwipeGram", isDirectory: true)
        if !FileManager.default.fileExists(atPath: directory.path) {
            try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true, attributes: nil)
        }
        return directory.appendingPathComponent("swipe-liked-videos-\(accountId).plist")
    }

    static func loadItems(accountId: Int64) -> [SwipeLikedVideoRef] {
        guard let fileURL = SwipeLikedVideoStore.makeFileURL(accountId: accountId), let data = try? Data(contentsOf: fileURL) else {
            return []
        }
        return (try? PropertyListDecoder().decode([SwipeLikedVideoRef].self, from: data)) ?? []
    }

    static func saveItems(_ items: [SwipeLikedVideoRef], accountId: Int64) {
        guard let fileURL = SwipeLikedVideoStore.makeFileURL(accountId: accountId) else {
            return
        }
        let encoder = PropertyListEncoder()
        encoder.outputFormat = .binary
        if let data = try? encoder.encode(items) {
            try? data.write(to: fileURL, options: .atomic)
        }
    }

    private func load() {
        guard let fileURL = self.fileURL, let data = try? Data(contentsOf: fileURL) else {
            return
        }
        if let decoded = try? PropertyListDecoder().decode([SwipeLikedVideoRef].self, from: data) {
            self.items = decoded
        }
    }

    private func save() {
        guard let fileURL = self.fileURL else {
            return
        }
        let encoder = PropertyListEncoder()
        encoder.outputFormat = .binary
        if let data = try? encoder.encode(self.items) {
            try? data.write(to: fileURL, options: .atomic)
        }
    }

    static func monthStart(for date: Date) -> Date {
        let calendar = Calendar(identifier: .gregorian)
        let components = calendar.dateComponents([.year, .month], from: date)
        return calendar.date(from: components) ?? date
    }

    static func monthTitle(for monthStart: Date) -> String {
        let calendar = Calendar(identifier: .gregorian)
        let components = calendar.dateComponents([.year, .month], from: monthStart)
        return "\(components.year ?? 0)年\(components.month ?? 0)月"
    }

    func monthGroups() -> [SwipeLikedMonthGroup] {
        var grouped: [Date: [SwipeLikedVideoRef]] = [:]
        for item in self.items {
            let monthStart = SwipeLikedVideoStore.monthStart(for: Date(timeIntervalSince1970: item.likedAt))
            grouped[monthStart, default: []].append(item)
        }
        return grouped.keys.sorted(by: >).map { monthStart in
            let items = (grouped[monthStart] ?? []).sorted { $0.likedAt > $1.likedAt }
            return SwipeLikedMonthGroup(monthStart: monthStart, title: SwipeLikedVideoStore.monthTitle(for: monthStart), items: items)
        }
    }

    func refs(monthStart: Date?) -> [SwipeLikedVideoRef] {
        let filtered: [SwipeLikedVideoRef]
        if let monthStart = monthStart {
            filtered = self.items.filter { SwipeLikedVideoStore.monthStart(for: Date(timeIntervalSince1970: $0.likedAt)) == monthStart }
        } else {
            filtered = self.items
        }
        return filtered.sorted { $0.likedAt > $1.likedAt }
    }

    func isLiked(messageId: MessageId) -> Bool {
        let key = "\(messageId.peerId.toInt64()):\(messageId.namespace):\(messageId.id)"
        return self.items.contains(where: { $0.key == key })
    }

    func add(_ item: SwipeVideoItem) {
        let key = "\(item.messageId.peerId.toInt64()):\(item.messageId.namespace):\(item.messageId.id)"
        let file = item.file
        if let index = self.items.firstIndex(where: { $0.key == key }) {
            let existing = self.items[index]
            self.items[index] = SwipeLikedVideoRef(
                peerId: existing.peerId,
                namespace: existing.namespace,
                messageId: existing.messageId,
                timestamp: item.index.timestamp,
                fileId: file.fileId.id,
                width: file.dimensions?.width ?? 0,
                height: file.dimensions?.height ?? 0,
                sourceTitle: item.sourceTitle,
                likedAt: existing.likedAt
            )
        } else {
            self.items.append(SwipeLikedVideoRef(
                peerId: item.messageId.peerId.toInt64(),
                namespace: item.messageId.namespace,
                messageId: item.messageId.id,
                timestamp: item.index.timestamp,
                fileId: file.fileId.id,
                width: file.dimensions?.width ?? 0,
                height: file.dimensions?.height ?? 0,
                sourceTitle: item.sourceTitle,
                likedAt: Date().timeIntervalSince1970
            ))
        }
        self.save()
    }

    func remove(messageId: MessageId) {
        let key = "\(messageId.peerId.toInt64()):\(messageId.namespace):\(messageId.id)"
        self.remove(keys: Set([key]))
    }

    func remove(keys: Set<String>) {
        let before = self.items.count
        self.items.removeAll(where: { keys.contains($0.key) })
        if self.items.count != before {
            self.save()
        }
    }
}

struct SwipeFavoriteVideoRef: Codable {
    let peerId: Int64
    let namespace: Int32
    let messageId: Int32
    let timestamp: Int32
    let fileId: Int64
    let width: Int32
    let height: Int32
    let sourceTitle: String
    let favoritedAt: Double

    var peer: PeerId {
        return PeerId(self.peerId)
    }

    var id: MessageId {
        return MessageId(peerId: PeerId(self.peerId), namespace: self.namespace, id: self.messageId)
    }

    var key: String {
        return "\(self.peerId):\(self.namespace):\(self.messageId)"
    }
}

final class SwipeFavoriteStore {
    private let fileURL: URL?
    private(set) var items: [SwipeFavoriteVideoRef] = []

    init(context: AccountContext) {
        let accountId = context.account.peerId.toInt64()
        self.fileURL = SwipeFavoriteStore.makeFileURL(accountId: accountId)
        self.load()
    }

    static func makeFileURL(accountId: Int64) -> URL? {
        guard let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else {
            return nil
        }
        let directory = base.appendingPathComponent("SwipeGram", isDirectory: true)
        if !FileManager.default.fileExists(atPath: directory.path) {
            try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true, attributes: nil)
        }
        return directory.appendingPathComponent("swipe-favorites-\(accountId).plist")
    }

    static func loadItems(accountId: Int64) -> [SwipeFavoriteVideoRef] {
        guard let fileURL = SwipeFavoriteStore.makeFileURL(accountId: accountId), let data = try? Data(contentsOf: fileURL) else {
            return []
        }
        return (try? PropertyListDecoder().decode([SwipeFavoriteVideoRef].self, from: data)) ?? []
    }

    static func saveItems(_ items: [SwipeFavoriteVideoRef], accountId: Int64) {
        guard let fileURL = SwipeFavoriteStore.makeFileURL(accountId: accountId) else {
            return
        }
        let encoder = PropertyListEncoder()
        encoder.outputFormat = .binary
        if let data = try? encoder.encode(items) {
            try? data.write(to: fileURL, options: .atomic)
        }
    }

    private func load() {
        guard let fileURL = self.fileURL, let data = try? Data(contentsOf: fileURL) else {
            return
        }
        if let decoded = try? PropertyListDecoder().decode([SwipeFavoriteVideoRef].self, from: data) {
            self.items = decoded
        }
    }

    private func save() {
        guard let fileURL = self.fileURL else {
            return
        }
        let encoder = PropertyListEncoder()
        encoder.outputFormat = .binary
        if let data = try? encoder.encode(self.items) {
            try? data.write(to: fileURL, options: .atomic)
        }
    }

    func isFavorited(messageId: MessageId) -> Bool {
        let key = "\(messageId.peerId.toInt64()):\(messageId.namespace):\(messageId.id)"
        return self.items.contains(where: { $0.key == key })
    }

    func add(_ item: SwipeVideoItem) {
        let key = "\(item.messageId.peerId.toInt64()):\(item.messageId.namespace):\(item.messageId.id)"
        let file = item.file
        if let index = self.items.firstIndex(where: { $0.key == key }) {
            let existing = self.items[index]
            self.items[index] = SwipeFavoriteVideoRef(
                peerId: existing.peerId,
                namespace: existing.namespace,
                messageId: existing.messageId,
                timestamp: item.index.timestamp,
                fileId: file.fileId.id,
                width: file.dimensions?.width ?? 0,
                height: file.dimensions?.height ?? 0,
                sourceTitle: item.sourceTitle,
                favoritedAt: existing.favoritedAt
            )
        } else {
            self.items.append(SwipeFavoriteVideoRef(
                peerId: item.messageId.peerId.toInt64(),
                namespace: item.messageId.namespace,
                messageId: item.messageId.id,
                timestamp: item.index.timestamp,
                fileId: file.fileId.id,
                width: file.dimensions?.width ?? 0,
                height: file.dimensions?.height ?? 0,
                sourceTitle: item.sourceTitle,
                favoritedAt: Date().timeIntervalSince1970
            ))
        }
        self.save()
    }
}

public enum SwipeVideoFeedMode {
    case sources
    case liked(monthStart: Date?)
    case peer(peerId: EnginePeer.Id, chatLocation: ChatLocation, title: String)

    var isSources: Bool {
        if case .sources = self {
            return true
        }
        return false
    }
}

private struct SwipeVideoPageResult {
    let peerId: EnginePeer.Id
    let messages: [Message]
    let hasMore: Bool
}

private struct SwipeVideoRef: Codable {
    let peerId: Int64
    let namespace: Int32
    let messageId: Int32
    let timestamp: Int32
    let fileId: Int64
    let width: Int32
    let height: Int32

    var peer: PeerId {
        return PeerId(self.peerId)
    }

    var id: MessageId {
        return MessageId(peerId: PeerId(self.peerId), namespace: self.namespace, id: self.messageId)
    }

    var key: String {
        return "\(self.peerId):\(self.namespace):\(self.messageId)"
    }
}

private struct SwipeVideoSourceCache: Codable {
    var peerId: Int64
    var title: String?
    var videos: [SwipeVideoRef]
    var earliestIndex: MessageIndex?
    var hasMore: Bool
    var lastScanAt: Double
}

private struct SwipeVideoPoolCache: Codable {
    var sources: [SwipeVideoSourceCache]
}

final class SwipeVideoFeedLoader {
    private let context: AccountContext
    private let pageSize: Int = 40
    private let watchedDefaultsKey: String
    private let recentlyShownDefaultsKey: String
    private let poolCacheURL: URL?
    private let mode: SwipeVideoFeedMode
    private let likedStore: SwipeLikedVideoStore?
    private let scanChatLocation: ChatLocation?
    private let overrideTitle: (EnginePeer.Id, String)?

    private static let maxWatchedKeys: Int = 500
    private static let maxRecentlyShownKeys: Int = 30

    private static let initialBatchSize: Int = 40
    private static let batchSize: Int = 40
    private static let scanPageSize: Int = 100
    private static let scanPageDelay: Double = 0.35

    private var maxVideosPerSource: Int {
        if case .peer = self.mode {
            return 1000
        }
        return 400
    }

    private var maxScanPagesPerRun: Int {
        if case .peer = self.mode {
            return 30
        }
        return 12
    }

    private var sourcePeerIds: [EnginePeer.Id] = []
    private var peerTitles: [EnginePeer.Id: String] = [:]
    private var contextHolders: [EnginePeer.Id: Atomic<ChatLocationContextHolder?>] = [:]
    private var sourceCaches: [EnginePeer.Id: SwipeVideoSourceCache] = [:]
    private var pendingRefs: [SwipeVideoRef] = []
    private var watchedKeys: [String] = []
    private var watchedKeySet = Set<String>()
    private var recentlyShownKeys: [String] = []
    private var recentlyShownKeySet = Set<String>()
    private var nextLocationId: Int32 = 0
    private var scanPagesRemaining: Int = 0
    private var scanSourceCursor: Int = 0
    private var scanGeneration: Int = 0

    private let titlesDisposable = MetaDisposable()
    private let pagesDisposable = MetaDisposable()
    private let scanDisposable = MetaDisposable()
    private let hydrateDisposable = MetaDisposable()

    private(set) var items: [SwipeVideoItem] = []
    private(set) var hasMore: Bool = false
    private(set) var isLoading: Bool = false

    var onUpdate: ((Bool) -> Void)?
    var onLoadingChanged: ((Bool) -> Void)?

    init(context: AccountContext, mode: SwipeVideoFeedMode = .sources, likedStore: SwipeLikedVideoStore? = nil) {
        self.context = context
        self.mode = mode
        self.likedStore = likedStore
        let accountId = context.account.peerId.toInt64()
        self.watchedDefaultsKey = "SwipeVideoFeed.\(accountId).watchedKeys"
        self.recentlyShownDefaultsKey = "SwipeVideoFeed.\(accountId).recentlyShownKeys"

        var cacheScope: String? = "default"
        var initialPeerIds: [EnginePeer.Id] = []
        var initialTitle: (EnginePeer.Id, String)?
        var initialChatLocation: ChatLocation?
        switch mode {
        case .sources:
            break
        case .liked:
            cacheScope = nil
        case let .peer(peerId, chatLocation, title):
            initialPeerIds = [peerId]
            initialTitle = (peerId, title)
            initialChatLocation = chatLocation
            cacheScope = "peer-\(peerId.toInt64())-thread-\(chatLocation.threadId ?? 0)"
        }
        self.sourcePeerIds = initialPeerIds
        self.overrideTitle = initialTitle
        self.scanChatLocation = initialChatLocation
        self.poolCacheURL = SwipeVideoFeedLoader.makePoolCacheFileURL(accountId: accountId, scope: cacheScope)

        let defaults = UserDefaults.standard
        if let stored = defaults.stringArray(forKey: self.watchedDefaultsKey) {
            self.watchedKeys = stored
            self.watchedKeySet = Set(stored)
        }
        if let stored = defaults.stringArray(forKey: self.recentlyShownDefaultsKey) {
            self.recentlyShownKeys = stored
            self.recentlyShownKeySet = Set(stored)
        }
        self.loadPoolCache()
    }

    deinit {
        self.titlesDisposable.dispose()
        self.pagesDisposable.dispose()
        self.scanDisposable.dispose()
        self.hydrateDisposable.dispose()
    }

    func setSources(_ peerIds: [EnginePeer.Id]) {
        self.sourcePeerIds = peerIds
    }

    private func key(for messageId: MessageId) -> String {
        return "\(messageId.peerId.toInt64()):\(messageId.namespace):\(messageId.id)"
    }

    func markWatched(_ messageId: MessageId) {
        let key = self.key(for: messageId)
        if !self.watchedKeySet.insert(key).inserted {
            return
        }
        self.watchedKeys.append(key)
        if self.watchedKeys.count > SwipeVideoFeedLoader.maxWatchedKeys {
            let overflow = self.watchedKeys.count - SwipeVideoFeedLoader.maxWatchedKeys
            let removed = Array(self.watchedKeys.prefix(overflow))
            self.watchedKeys.removeFirst(overflow)
            for removedKey in removed {
                self.watchedKeySet.remove(removedKey)
            }
        }
        UserDefaults.standard.set(self.watchedKeys, forKey: self.watchedDefaultsKey)
    }

    func markShown(_ messageId: MessageId) {
        let key = self.key(for: messageId)
        if self.recentlyShownKeySet.contains(key) {
            self.recentlyShownKeys.removeAll(where: { $0 == key })
        }
        self.recentlyShownKeySet.insert(key)
        self.recentlyShownKeys.append(key)
        if self.recentlyShownKeys.count > SwipeVideoFeedLoader.maxRecentlyShownKeys {
            let overflow = self.recentlyShownKeys.count - SwipeVideoFeedLoader.maxRecentlyShownKeys
            let removed = Array(self.recentlyShownKeys.prefix(overflow))
            self.recentlyShownKeys.removeFirst(overflow)
            for removedKey in removed {
                self.recentlyShownKeySet.remove(removedKey)
            }
        }
        UserDefaults.standard.set(self.recentlyShownKeys, forKey: self.recentlyShownDefaultsKey)
    }

    private static func makePoolCacheFileURL(accountId: Int64, scope: String?) -> URL? {
        guard let scope = scope else {
            return nil
        }
        guard let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else {
            return nil
        }
        let directory = base.appendingPathComponent("SwipeGram", isDirectory: true)
        if !FileManager.default.fileExists(atPath: directory.path) {
            try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true, attributes: nil)
        }
        if scope == "default" {
            return directory.appendingPathComponent("swipe-video-pool-\(accountId).plist")
        }
        return directory.appendingPathComponent("swipe-video-pool-\(accountId)-\(scope).plist")
    }

    private func loadPoolCache() {
        guard let url = self.poolCacheURL, let data = try? Data(contentsOf: url) else {
            return
        }
        if let decoded = try? PropertyListDecoder().decode(SwipeVideoPoolCache.self, from: data) {
            for source in decoded.sources {
                self.sourceCaches[PeerId(source.peerId)] = source
            }
        }
    }

    private func savePoolCache() {
        guard let url = self.poolCacheURL else {
            return
        }
        let cache = SwipeVideoPoolCache(sources: self.sourceCaches.values.sorted { $0.peerId < $1.peerId })
        let encoder = PropertyListEncoder()
        encoder.outputFormat = .binary
        if let data = try? encoder.encode(cache) {
            try? data.write(to: url, options: .atomic)
        }
    }

    private func pruneCaches() {
        let valid = Set(self.sourcePeerIds.map { $0.toInt64() })
        var changed = false
        for peerId in Array(self.sourceCaches.keys) {
            if !valid.contains(peerId.toInt64()) {
                self.sourceCaches.removeValue(forKey: peerId)
                changed = true
            }
        }
        if changed {
            self.savePoolCache()
        }
    }

    private func makeRef(liked: SwipeLikedVideoRef) -> SwipeVideoRef {
        return SwipeVideoRef(peerId: liked.peerId, namespace: liked.namespace, messageId: liked.messageId, timestamp: liked.timestamp, fileId: liked.fileId, width: liked.width, height: liked.height)
    }

    private func makeRef(message: Message) -> SwipeVideoRef? {
        guard let file = swipeVideoFileForMessage(message) else {
            return nil
        }
        return SwipeVideoRef(
            peerId: message.id.peerId.toInt64(),
            namespace: message.id.namespace,
            messageId: message.id.id,
            timestamp: message.index.timestamp,
            fileId: file.fileId.id,
            width: file.dimensions?.width ?? 0,
            height: file.dimensions?.height ?? 0
        )
    }

    @discardableResult
    private func mergeRefs(_ refs: [SwipeVideoRef], into cache: inout SwipeVideoSourceCache) -> [SwipeVideoRef] {
        var existing = Set(cache.videos.map { $0.key })
        var added: [SwipeVideoRef] = []
        for ref in refs {
            if existing.insert(ref.key).inserted {
                cache.videos.append(ref)
                added.append(ref)
            }
        }
        if cache.videos.count > self.maxVideosPerSource {
            cache.videos.sort { $0.timestamp > $1.timestamp }
            cache.videos = Array(cache.videos.prefix(self.maxVideosPerSource))
        }
        return added
    }

    private func sourceHasMore(_ cache: SwipeVideoSourceCache) -> Bool {
        return cache.hasMore && cache.earliestIndex != nil && cache.videos.count < self.maxVideosPerSource
    }

    private func hasAnySourceMore() -> Bool {
        for peerId in self.sourcePeerIds {
            if let cache = self.sourceCaches[peerId], self.sourceHasMore(cache) {
                return true
            }
        }
        return false
    }

    private func allCachedRefs() -> [SwipeVideoRef] {
        var refs: [SwipeVideoRef] = []
        for peerId in self.sourcePeerIds {
            if let cache = self.sourceCaches[peerId] {
                refs.append(contentsOf: cache.videos)
            }
        }
        return refs
    }

    private func shuffleRefs(_ refs: [SwipeVideoRef]) -> [SwipeVideoRef] {
        if refs.isEmpty {
            return []
        }
        var grouped: [Int64: [SwipeVideoRef]] = [:]
        var peerOrder: [Int64] = []
        for ref in refs {
            if grouped[ref.peerId] == nil {
                peerOrder.append(ref.peerId)
            }
            grouped[ref.peerId, default: []].append(ref)
        }
        let groups = peerOrder.map { (grouped[$0] ?? []).shuffled() }
        var interleaved: [SwipeVideoRef] = []
        var positions = Array(repeating: 0, count: groups.count)
        var remaining = refs.count
        while remaining > 0 {
            for groupIndex in 0 ..< groups.count {
                let group = groups[groupIndex]
                if positions[groupIndex] < group.count {
                    interleaved.append(group[positions[groupIndex]])
                    positions[groupIndex] += 1
                    remaining -= 1
                }
            }
        }
        let available = interleaved.filter { !self.recentlyShownKeySet.contains($0.key) }
        let recent = interleaved.filter { self.recentlyShownKeySet.contains($0.key) }
        if available.isEmpty {
            self.recentlyShownKeys.removeAll()
            self.recentlyShownKeySet.removeAll()
            UserDefaults.standard.set(self.recentlyShownKeys, forKey: self.recentlyShownDefaultsKey)
            return interleaved
        }
        return available + recent.shuffled()
    }

    func reload() {
        self.scanDisposable.set(nil)
        self.scanGeneration += 1
        self.hydrateDisposable.set(nil)
        self.titlesDisposable.set(nil)
        self.pagesDisposable.set(nil)
        self.contextHolders.removeAll()
        self.peerTitles.removeAll()
        self.items = []
        self.pendingRefs = []
        self.hasMore = false
        self.pruneCaches()

        if case let .liked(monthStart) = self.mode {
            let likedRefs = self.likedStore?.refs(monthStart: monthStart) ?? []
            if likedRefs.isEmpty {
                self.setLoading(false)
                self.hasMore = false
                self.onUpdate?(true)
                return
            }
            self.peerTitles = [:]
            for likedRef in likedRefs {
                self.peerTitles[likedRef.peer] = likedRef.sourceTitle
            }
            self.setLoading(true)
            self.pendingRefs = self.shuffleRefs(likedRefs.map { self.makeRef(liked: $0) })
            let batchRefs = self.takePendingRefs(count: SwipeVideoFeedLoader.initialBatchSize)
            self.hydrateRefs(batchRefs, isReload: true)
            return
        }

        let peerIds = self.sourcePeerIds
        if peerIds.isEmpty {
            self.setLoading(false)
            self.onUpdate?(true)
            return
        }

        self.setLoading(true)
        let presentationData = self.context.sharedContext.currentPresentationData.with { $0 }
        let titlesSignal: Signal<[EnginePeer.Id: String], NoError> = self.context.engine.data.get(
            EngineDataMap(peerIds.map { TelegramEngine.EngineData.Item.Peer.Peer(id: $0) })
        )
        |> map { peers -> [EnginePeer.Id: String] in
            var result: [EnginePeer.Id: String] = [:]
            for (peerId, maybePeer) in peers {
                if let peer = maybePeer {
                    result[peerId] = peer.displayTitle(strings: presentationData.strings, displayOrder: presentationData.nameDisplayOrder)
                }
            }
            return result
        }
        self.titlesDisposable.set((titlesSignal |> deliverOnMainQueue).startStrict(next: { [weak self] titles in
            guard let self else {
                return
            }
            self.peerTitles = titles
            if let overrideTitle = self.overrideTitle {
                self.peerTitles[overrideTitle.0] = overrideTitle.1
            }
            self.startInitialPages()
        }))
    }

    private func startInitialPages() {
        let peerIds = self.sourcePeerIds
        let signals: [Signal<SwipeVideoPageResult, NoError>] = peerIds.map { peerId in
            return self.pageSignal(peerId: peerId, location: .Initial(count: self.pageSize))
            |> map { result -> SwipeVideoPageResult in
                return SwipeVideoPageResult(peerId: peerId, messages: result.messages, hasMore: result.hasMore)
            }
        }
        self.pagesDisposable.set((combineLatest(signals)
        |> deliverOnMainQueue).startStrict(next: { [weak self] results in
            guard let self else {
                return
            }
            for result in results {
                self.mergeLatestPage(peerId: result.peerId, messages: result.messages, hasMore: result.hasMore)
            }
            self.savePoolCache()
            let orderedRefs = self.shuffleRefs(self.allCachedRefs())
            self.pendingRefs = orderedRefs
            let batchRefs = self.takePendingRefs(count: SwipeVideoFeedLoader.initialBatchSize)
            self.hydrateRefs(batchRefs, isReload: true)
            self.startBackgroundScan()
        }))
    }

    private func mergeLatestPage(peerId: EnginePeer.Id, messages: [Message], hasMore: Bool) {
        let isNewSource = self.sourceCaches[peerId] == nil
        var cache = self.sourceCaches[peerId] ?? SwipeVideoSourceCache(
            peerId: peerId.toInt64(),
            title: self.peerTitles[peerId],
            videos: [],
            earliestIndex: nil,
            hasMore: hasMore,
            lastScanAt: 0.0
        )
        cache.title = self.peerTitles[peerId] ?? cache.title
        let refs = messages.compactMap { self.makeRef(message: $0) }
        let _ = self.mergeRefs(refs, into: &cache)
        if let pageEarliest = messages.map({ $0.index }).min() {
            if let existingEarliest = cache.earliestIndex {
                cache.earliestIndex = min(existingEarliest, pageEarliest)
            } else {
                cache.earliestIndex = pageEarliest
            }
        }
        if isNewSource {
            cache.hasMore = hasMore
        }
        self.sourceCaches[peerId] = cache
    }

    private func takePendingRefs(count: Int) -> [SwipeVideoRef] {
        if self.pendingRefs.isEmpty {
            return []
        }
        let takeCount = min(count, self.pendingRefs.count)
        let refs = Array(self.pendingRefs.prefix(takeCount))
        self.pendingRefs.removeFirst(takeCount)
        return refs
    }

    private func hydrateRefs(_ refs: [SwipeVideoRef], isReload: Bool) {
        if refs.isEmpty {
            self.setLoading(false)
            self.hasMore = !self.pendingRefs.isEmpty || self.hasAnySourceMore()
            self.onUpdate?(isReload)
            return
        }
        let ids = Set(refs.map { $0.id })
        let signal = self.context.engine.data.get(TelegramEngine.EngineData.Item.Messages.Messages(ids: ids))
        self.hydrateDisposable.set((signal |> deliverOnMainQueue).startStrict(next: { [weak self] engineMessages in
            guard let self else {
                return
            }
            var messageById: [MessageId: Message] = [:]
            for (id, message) in engineMessages {
                messageById[id] = message._asMessage()
            }
            var hydratedItems: [SwipeVideoItem] = []
            var missingKeys = Set<String>()
            for ref in refs {
                if let message = messageById[ref.id], let item = self.makeItem(message: message, peerId: ref.peer) {
                    hydratedItems.append(item)
                } else {
                    missingKeys.insert(ref.key)
                }
            }
            if !missingKeys.isEmpty {
                self.removeRefs(keys: missingKeys)
            }
            if isReload {
                self.items = hydratedItems
            } else {
                self.items.append(contentsOf: hydratedItems)
            }
            if hydratedItems.isEmpty && !self.pendingRefs.isEmpty {
                let nextRefs = self.takePendingRefs(count: SwipeVideoFeedLoader.batchSize)
                DispatchQueue.main.async { [weak self] in
                    self?.hydrateRefs(nextRefs, isReload: isReload)
                }
                return
            }
            self.setLoading(false)
            self.hasMore = !self.pendingRefs.isEmpty || self.hasAnySourceMore()
            self.onUpdate?(isReload)
        }))
    }

    private func removeRefs(keys: Set<String>) {
        self.pendingRefs.removeAll(where: { keys.contains($0.key) })
        var changed = false
        for peerId in Array(self.sourceCaches.keys) {
            guard var cache = self.sourceCaches[peerId] else {
                continue
            }
            let before = cache.videos.count
            cache.videos.removeAll(where: { keys.contains($0.key) })
            if cache.videos.count != before {
                self.sourceCaches[peerId] = cache
                changed = true
            }
        }
        if changed {
            self.savePoolCache()
        }
        if case .liked = self.mode {
            self.likedStore?.remove(keys: keys)
        }
    }

    func loadMore() {
        if self.isLoading {
            return
        }
        if self.pendingRefs.isEmpty {
            self.hasMore = self.hasAnySourceMore()
            return
        }
        self.setLoading(true)
        let refs = self.takePendingRefs(count: SwipeVideoFeedLoader.batchSize)
        self.hydrateRefs(refs, isReload: false)
    }

    private func startBackgroundScan() {
        self.scanDisposable.set(nil)
        self.scanGeneration += 1
        self.scanPagesRemaining = self.maxScanPagesPerRun
        self.scanSourceCursor = 0
        self.scanNextPage()
    }

    private func nextScannableSource() -> EnginePeer.Id? {
        let count = self.sourcePeerIds.count
        guard count > 0 else {
            return nil
        }
        for offset in 0 ..< count {
            let index = (self.scanSourceCursor + offset) % count
            let peerId = self.sourcePeerIds[index]
            if let cache = self.sourceCaches[peerId], self.sourceHasMore(cache) {
                self.scanSourceCursor = (index + 1) % count
                return peerId
            }
        }
        return nil
    }

    private func scanNextPage() {
        guard self.scanPagesRemaining > 0 else {
            return
        }
        guard let peerId = self.nextScannableSource(), let cache = self.sourceCaches[peerId], let earliest = cache.earliestIndex else {
            return
        }
        let location = ChatHistoryLocation.Navigation(index: .message(earliest), anchorIndex: .message(earliest), count: SwipeVideoFeedLoader.scanPageSize, highlight: false)
        self.scanPagesRemaining -= 1
        let generation = self.scanGeneration
        let signal = self.pageSignal(peerId: peerId, location: location)
        self.scanDisposable.set((signal |> deliverOnMainQueue).startStrict(next: { [weak self] result in
            guard let self, self.scanGeneration == generation else {
                return
            }
            self.handleScanPage(peerId: peerId, previousEarliest: earliest, result: result)
            DispatchQueue.main.asyncAfter(deadline: .now() + SwipeVideoFeedLoader.scanPageDelay) { [weak self] in
                guard let self, self.scanGeneration == generation else {
                    return
                }
                self.scanNextPage()
            }
        }))
    }

    private func handleScanPage(peerId: EnginePeer.Id, previousEarliest: MessageIndex, result: (messages: [Message], hasMore: Bool)) {
        guard var cache = self.sourceCaches[peerId] else {
            return
        }
        let olderMessages = result.messages.filter { $0.index < previousEarliest }
        guard let earliest = olderMessages.map({ $0.index }).min() else {
            cache.hasMore = false
            cache.lastScanAt = Date().timeIntervalSince1970
            self.sourceCaches[peerId] = cache
            self.savePoolCache()
            self.hasMore = !self.pendingRefs.isEmpty || self.hasAnySourceMore()
            return
        }
        let refs = olderMessages.compactMap { self.makeRef(message: $0) }
        let addedRefs = self.mergeRefs(refs, into: &cache)
        cache.earliestIndex = earliest
        cache.hasMore = result.hasMore && cache.videos.count < self.maxVideosPerSource
        cache.lastScanAt = Date().timeIntervalSince1970
        self.sourceCaches[peerId] = cache
        self.savePoolCache()
        if !addedRefs.isEmpty {
            self.pendingRefs.append(contentsOf: addedRefs.shuffled())
            self.pendingRefs.shuffle()
        }
        self.hasMore = !self.pendingRefs.isEmpty || self.hasAnySourceMore()
    }

    private func makeItem(message: Message, peerId: EnginePeer.Id) -> SwipeVideoItem? {
        guard let file = swipeVideoFileForMessage(message) else {
            return nil
        }
        let title = self.peerTitles[peerId] ?? self.sourceCaches[peerId]?.title ?? "未知来源"
        return SwipeVideoItem(
            message: message,
            file: file,
            peerId: peerId,
            sourceTitle: title,
            caption: message.text,
            messageId: message.id,
            index: message.index
        )
    }

    private func setLoading(_ loading: Bool) {
        if self.isLoading != loading {
            self.isLoading = loading
            self.onLoadingChanged?(loading)
        }
    }

    private func pageSignal(peerId: EnginePeer.Id, location: ChatHistoryLocation) -> Signal<(messages: [Message], hasMore: Bool), NoError> {
        let holder: Atomic<ChatLocationContextHolder?>
        if let existing = self.contextHolders[peerId] {
            holder = existing
        } else {
            holder = Atomic<ChatLocationContextHolder?>(value: nil)
            self.contextHolders[peerId] = holder
        }
        self.nextLocationId += 1
        let locationId = self.nextLocationId
        return preloadedChatHistoryViewForLocation(
            ChatHistoryLocationInput(content: location, id: locationId),
            context: self.context,
            chatLocation: self.scanChatLocation ?? .peer(id: peerId),
            subject: nil,
            chatLocationContextHolder: holder,
            fixedCombinedReadStates: nil,
            tag: nil,
            additionalData: []
        )
        |> mapToSignal { update -> Signal<(messages: [Message], hasMore: Bool), NoError> in
            switch update {
            case let .HistoryView(view, _, _, _, _, _, _):
                if view.isLoading {
                    return .complete()
                }
                let messages = view.entries.map { $0.message }
                let hasMore = view.holeEarlier || view.earlierId != nil
                return .single((messages: messages, hasMore: hasMore))
            case .Loading(_, _):
                return .complete()
            }
        }
        |> take(1)
    }
}
