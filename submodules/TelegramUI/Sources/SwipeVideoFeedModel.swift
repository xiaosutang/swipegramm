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
    private static let defaultsKey = "SwipeVideoFeed.sourcePeerIds"

    private(set) var peerIds: [EnginePeer.Id]

    init() {
        let stored = UserDefaults.standard.array(forKey: SwipeVideoSourceStore.defaultsKey) as? [NSNumber] ?? []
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
        UserDefaults.standard.set(ids.map { NSNumber(value: $0.toInt64()) }, forKey: SwipeVideoSourceStore.defaultsKey)
    }
}

private struct SwipeVideoPageResult {
    let peerId: EnginePeer.Id
    let messages: [Message]
    let hasMore: Bool
}

final class SwipeVideoFeedLoader {
    private let context: AccountContext
    private let pageSize: Int = 40

    private var sourcePeerIds: [EnginePeer.Id] = []
    private var peerTitles: [EnginePeer.Id: String] = [:]
    private var contextHolders: [EnginePeer.Id: Atomic<ChatLocationContextHolder?>] = [:]
    private var earliestIndices: [EnginePeer.Id: MessageIndex] = [:]
    private var hasMoreByPeer: [EnginePeer.Id: Bool] = [:]
    private var seenMessageIds = Set<MessageId>()
    private var watchedMessageIds = Set<MessageId>()
    private var nextLocationId: Int32 = 0

    private let titlesDisposable = MetaDisposable()
    private let pagesDisposable = MetaDisposable()

    private(set) var items: [SwipeVideoItem] = []
    private(set) var hasMore: Bool = false
    private(set) var isLoading: Bool = false

    var onUpdate: ((Bool) -> Void)?
    var onLoadingChanged: ((Bool) -> Void)?

    init(context: AccountContext) {
        self.context = context
    }

    deinit {
        self.titlesDisposable.dispose()
        self.pagesDisposable.dispose()
    }

    func setSources(_ peerIds: [EnginePeer.Id]) {
        self.sourcePeerIds = peerIds
    }

    func markWatched(_ messageId: MessageId) {
        self.watchedMessageIds.insert(messageId)
    }

    private func shuffledFeedItems(_ items: [SwipeVideoItem]) -> [SwipeVideoItem] {
        let shuffled = items.shuffled()
        guard !self.watchedMessageIds.isEmpty else {
            return shuffled
        }
        var unseen: [SwipeVideoItem] = []
        var watched: [SwipeVideoItem] = []
        for item in shuffled {
            if self.watchedMessageIds.contains(item.messageId) {
                watched.append(item)
            } else {
                unseen.append(item)
            }
        }
        return unseen + watched
    }

    func reload() {
        self.titlesDisposable.set(nil)
        self.pagesDisposable.set(nil)
        self.seenMessageIds.removeAll()
        self.earliestIndices.removeAll()
        self.hasMoreByPeer.removeAll()
        self.contextHolders.removeAll()
        self.peerTitles.removeAll()
        self.items = []
        self.hasMore = false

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
            var allItems: [SwipeVideoItem] = []
            for result in results {
                self.hasMoreByPeer[result.peerId] = result.hasMore
                if let earliest = result.messages.map({ $0.index }).min() {
                    self.earliestIndices[result.peerId] = earliest
                }
                for message in result.messages {
                    if let item = self.makeItem(message: message, peerId: result.peerId) {
                        if self.seenMessageIds.insert(item.messageId).inserted {
                            allItems.append(item)
                        }
                    }
                }
            }
            self.items = self.shuffledFeedItems(allItems)
            self.hasMore = self.hasMoreByPeer.values.contains(true)
            self.setLoading(false)
            self.onUpdate?(true)
        }))
    }

    func loadMore() {
        if self.isLoading {
            return
        }
        let peerIds = self.sourcePeerIds.filter { self.hasMoreByPeer[$0] == true && self.earliestIndices[$0] != nil }
        if peerIds.isEmpty {
            self.hasMore = false
            self.onUpdate?(false)
            return
        }

        self.setLoading(true)
        let signals: [Signal<SwipeVideoPageResult, NoError>] = peerIds.compactMap { peerId in
            guard let earliest = self.earliestIndices[peerId] else {
                return nil
            }
            let location = ChatHistoryLocation.Navigation(index: .message(earliest), anchorIndex: .message(earliest), count: self.pageSize, highlight: false)
            return self.pageSignal(peerId: peerId, location: location)
            |> map { result -> SwipeVideoPageResult in
                return SwipeVideoPageResult(peerId: peerId, messages: result.messages, hasMore: result.hasMore)
            }
        }
        self.pagesDisposable.set((combineLatest(signals)
        |> deliverOnMainQueue).startStrict(next: { [weak self] results in
            guard let self else {
                return
            }
            var newItems: [SwipeVideoItem] = []
            for result in results {
                let previousEarliest = self.earliestIndices[result.peerId]
                var olderMessages: [Message] = []
                for message in result.messages {
                    if let previousEarliest = previousEarliest, message.index < previousEarliest {
                        olderMessages.append(message)
                    }
                }
                if let earliest = olderMessages.map({ $0.index }).min() {
                    self.earliestIndices[result.peerId] = earliest
                    self.hasMoreByPeer[result.peerId] = result.hasMore
                } else {
                    self.hasMoreByPeer[result.peerId] = false
                }
                for message in olderMessages {
                    if let item = self.makeItem(message: message, peerId: result.peerId) {
                        if self.seenMessageIds.insert(item.messageId).inserted {
                            newItems.append(item)
                        }
                    }
                }
            }
            if !newItems.isEmpty {
                self.items.append(contentsOf: self.shuffledFeedItems(newItems))
            }
            self.hasMore = self.hasMoreByPeer.values.contains(true)
            self.setLoading(false)
            self.onUpdate?(false)
        }))
    }

    private func makeItem(message: Message, peerId: EnginePeer.Id) -> SwipeVideoItem? {
        guard let file = swipeVideoFileForMessage(message) else {
            return nil
        }
        let title = self.peerTitles[peerId] ?? "未知来源"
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
            chatLocation: .peer(id: peerId),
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
