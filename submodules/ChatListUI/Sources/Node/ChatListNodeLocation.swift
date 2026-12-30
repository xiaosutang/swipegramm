import Foundation
import Postbox
import TelegramCore
import SwiftSignalKit
import Display
import TelegramUIPreferences
import AccountContext

public enum ChatListNodeLocation: Equatable {
    case initial(count: Int, filter: ChatListFilter?)
    case navigation(index: EngineChatList.Item.Index, filter: ChatListFilter?)
    case scroll(index: EngineChatList.Item.Index, sourceIndex: EngineChatList.Item.Index, scrollPosition: ListViewScrollPosition, animated: Bool, filter: ChatListFilter?)
    
    public var filter: ChatListFilter? {
        switch self {
        case let .initial(_, filter):
            return filter
        case let .navigation(_, filter):
            return filter
        case let .scroll(_, _, _, _, filter):
            return filter
        }
    }
}

public struct ChatListNodeViewUpdate {
    public let list: EngineChatList
    public let type: ViewUpdateType
    public let scrollPosition: ChatListNodeViewScrollPosition?
    
    public init(list: EngineChatList, type: ViewUpdateType, scrollPosition: ChatListNodeViewScrollPosition?) {
        self.list = list
        self.type = type
        self.scrollPosition = scrollPosition
    }
}

private func communityPeerId(item: EngineChatList.Item) -> EnginePeer.Id? {
    guard case let .chatList(peerId) = item.id else {
        return nil
    }
    if let peer = item.renderedPeer.peer, case let .community(community) = peer, community.collapsedInDialogs == true {
        return peerId
    } else {
        return nil
    }
}

private func filteredCommunityChatListItems(_ items: [EngineChatList.Item]) -> [EngineChatList.Item] {
    return items.filter { item in
        if let peer = item.renderedPeer.peer, case let .community(community) = peer {
            return community.collapsedInDialogs == true
        } else {
            return true
        }
    }
}

private final class SwipeGramBlockedReadStateCache {
    private struct Key: Hashable {
        let accountId: Int64
        let peerId: Int64
        let namespace: Int32
    }

    private struct Entry {
        let blocked: Set<Int64>
        var minId: Int32
        let maxId: Int32
        var unreadCount: Int32
        var blockedIds: Set<Int32>
    }

    private var entries: [Key: Entry] = [:]
    private let lock = NSLock()
    private let maxEntries = 2048

    func cachedExcludedCount(accountId: Int64, peerId: Int64, namespace: Int32, minId: Int32, maxId: Int32, unreadCount: Int32, blocked: Set<Int64>) -> Int32? {
        self.lock.lock()
        defer { self.lock.unlock() }
        let key = Key(accountId: accountId, peerId: peerId, namespace: namespace)
        guard let entry = self.entries[key], entry.blocked == blocked, entry.minId == minId, entry.maxId == maxId, entry.unreadCount == unreadCount else {
            return nil
        }
        return Int32(entry.blockedIds.count)
    }

    func resolveExcludedCount(accountId: Int64, peerId: Int64, namespace: Int32, minId: Int32, maxId: Int32, unreadCount: Int32, blocked: Set<Int64>, scan: (Int32, Int32) -> [Int32]) -> Int32 {
        let key = Key(accountId: accountId, peerId: peerId, namespace: namespace)

        self.lock.lock()
        if let entry = self.entries[key], entry.blocked == blocked, minId >= entry.minId {
            if maxId == entry.maxId && (minId > entry.minId || unreadCount == entry.unreadCount) {
                var ids = entry.blockedIds
                if minId > entry.minId {
                    ids = ids.filter { $0 > minId }
                }
                self.entries[key] = Entry(blocked: blocked, minId: minId, maxId: maxId, unreadCount: unreadCount, blockedIds: ids)
                self.lock.unlock()
                return Int32(ids.count)
            } else if maxId > entry.maxId {
                let scanMinId = entry.maxId + 1
                self.lock.unlock()
                let newIds = Set(scan(scanMinId, maxId).filter { $0 >= scanMinId && $0 <= maxId })
                self.lock.lock()
                var ids = entry.blockedIds.filter { $0 > minId }
                ids.formUnion(newIds.filter { $0 > minId })
                if self.entries.count >= self.maxEntries {
                    self.entries.removeAll()
                }
                self.entries[key] = Entry(blocked: blocked, minId: minId, maxId: maxId, unreadCount: unreadCount, blockedIds: ids)
                self.lock.unlock()
                return Int32(ids.count)
            }
        }
        self.lock.unlock()

        let ids = Set(scan(minId, maxId).filter { $0 >= minId && $0 <= maxId })
        self.lock.lock()
        if self.entries.count >= self.maxEntries {
            self.entries.removeAll()
        }
        self.entries[key] = Entry(blocked: blocked, minId: minId, maxId: maxId, unreadCount: unreadCount, blockedIds: ids)
        self.lock.unlock()
        return Int32(ids.count)
    }
}

private let swipeGramBlockedReadStateCache = SwipeGramBlockedReadStateCache()

private func swipeGramFilteredItems(accountId: Int64, items: [EngineChatList.Item], blockedUserIds: Set<Int64>, cachedOnly: Bool, transaction: Transaction?) -> [EngineChatList.Item]? {
    var result: [EngineChatList.Item] = []
    result.reserveCapacity(items.count)
    for item in items {
        let messages = item.messages.filter { message in
            guard let author = message.author else {
                return true
            }
            return !blockedUserIds.contains(author.id.toInt64())
        }
        var readCounters = item.readCounters
        if let counters = item.readCounters, counters.count > 0, case let .chatList(peerId) = item.id, let state = counters._asReadCounters() {
            var states: [(MessageId.Namespace, PeerReadState)] = []
            for (namespace, peerState) in state.states {
                switch peerState {
                case let .idBased(maxIncomingReadId, maxOutgoingReadId, maxKnownId, count, markedUnread):
                    if count > 0 && maxIncomingReadId < maxKnownId && maxIncomingReadId < Int32.max {
                        let minId = maxIncomingReadId + 1
                        let maxId = maxKnownId
                        let excluded: Int32?
                        if cachedOnly {
                            excluded = swipeGramBlockedReadStateCache.cachedExcludedCount(accountId: accountId, peerId: peerId.toInt64(), namespace: namespace, minId: minId, maxId: maxId, unreadCount: count, blocked: blockedUserIds)
                        } else if let transaction {
                            excluded = swipeGramBlockedReadStateCache.resolveExcludedCount(accountId: accountId, peerId: peerId.toInt64(), namespace: namespace, minId: minId, maxId: maxId, unreadCount: count, blocked: blockedUserIds, scan: { scanMinId, scanMaxId in
                                transaction.swipeGramBlockedMessageIds(peerId: peerId, namespace: namespace, minId: scanMinId, maxId: scanMaxId, excludingAuthorIds: blockedUserIds)
                            })
                        } else {
                            excluded = nil
                        }
                        if let excluded {
                            let filteredCount = max(0, count - excluded)
                            states.append((namespace, .idBased(maxIncomingReadId: maxIncomingReadId, maxOutgoingReadId: maxOutgoingReadId, maxKnownId: maxKnownId, count: filteredCount, markedUnread: markedUnread)))
                        } else if cachedOnly {
                            return nil
                        } else {
                            states.append((namespace, peerState))
                        }
                    } else {
                        states.append((namespace, peerState))
                    }
                case .indexBased:
                    states.append((namespace, peerState))
                }
            }
            readCounters = EnginePeerReadCounters(state: CombinedPeerReadState(states: states), isMuted: counters.isMuted)
        }
        result.append(item.withUpdatedCommunitySummary(messages: messages, readCounters: readCounters))
    }
    return result
}

private func swipeGramFilterChatListUpdate(account: Account, update: ChatListNodeViewUpdate) -> Signal<ChatListNodeViewUpdate, NoError> {
    let blockedUserIds = Set(SwipeGramSettings.forAccount(account.id.int64).blockedUserIds)
    guard !blockedUserIds.isEmpty else {
        return .single(update)
    }
    let needsFilter = update.list.items.contains { item in
        if item.messages.contains(where: { message in
            if let author = message.author {
                return blockedUserIds.contains(author.id.toInt64())
            }
            return false
        }) {
            return true
        }
        if let counters = item.readCounters, counters.count > 0 {
            return true
        }
        return false
    }
    guard needsFilter else {
        return .single(update)
    }
    let accountId = account.id.int64
    if let items = swipeGramFilteredItems(accountId: accountId, items: update.list.items, blockedUserIds: blockedUserIds, cachedOnly: true, transaction: nil) {
        let list = EngineChatList(
            items: items,
            groupItems: update.list.groupItems,
            additionalItems: update.list.additionalItems,
            hasEarlier: update.list.hasEarlier,
            hasLater: update.list.hasLater,
            isLoading: update.list.isLoading
        )
        return .single(ChatListNodeViewUpdate(list: list, type: update.type, scrollPosition: update.scrollPosition))
    }
    return account.postbox.transaction { transaction -> EngineChatList in
        let items = swipeGramFilteredItems(accountId: accountId, items: update.list.items, blockedUserIds: blockedUserIds, cachedOnly: false, transaction: transaction) ?? update.list.items
        return EngineChatList(
            items: items,
            groupItems: update.list.groupItems,
            additionalItems: update.list.additionalItems,
            hasEarlier: update.list.hasEarlier,
            hasLater: update.list.hasLater,
            isLoading: update.list.isLoading
        )
    }
    |> map { list in
        return ChatListNodeViewUpdate(list: list, type: update.type, scrollPosition: update.scrollPosition)
    }
}

private func chatListNodeViewUpdateWithCommunitySummaries(account: Account, update: ChatListNodeViewUpdate) -> Signal<ChatListNodeViewUpdate, NoError> {
    let baseItems = filteredCommunityChatListItems(update.list.items)
    let baseList = EngineChatList(
        items: baseItems,
        groupItems: update.list.groupItems,
        additionalItems: update.list.additionalItems,
        hasEarlier: update.list.hasEarlier,
        hasLater: update.list.hasLater,
        isLoading: update.list.isLoading
    )
    let baseUpdate = ChatListNodeViewUpdate(list: baseList, type: update.type, scrollPosition: update.scrollPosition)

    let communityIds = baseItems.compactMap { item in
        return communityPeerId(item: item)
    }
    if communityIds.isEmpty {
        return swipeGramFilterChatListUpdate(account: account, update: baseUpdate)
    }

    var isFirstSummary = true
    return communityChatListItemSummaries(postbox: account.postbox, communityIds: communityIds)
    |> map { summaries -> ChatListNodeViewUpdate in
        let updatedType: ViewUpdateType
        let updatedScrollPosition: ChatListNodeViewScrollPosition?
        if isFirstSummary {
            updatedType = update.type
            updatedScrollPosition = update.scrollPosition
            isFirstSummary = false
        } else {
            updatedType = .Generic
            updatedScrollPosition = nil
        }

        let items = baseItems.map { item -> EngineChatList.Item in
            guard let communityId = communityPeerId(item: item), let summary = summaries[communityId], summary.hasLinkedPeers else {
                return item
            }
            let messages = summary.topMessage.map { [$0] } ?? item.messages
            return item.withUpdatedCommunitySummary(messages: messages, readCounters: summary.readCounters ?? item.readCounters)
        }

        let list = EngineChatList(
            items: items,
            groupItems: baseList.groupItems,
            additionalItems: baseList.additionalItems,
            hasEarlier: baseList.hasEarlier,
            hasLater: baseList.hasLater,
            isLoading: baseList.isLoading
        )
        return ChatListNodeViewUpdate(list: list, type: updatedType, scrollPosition: updatedScrollPosition)
    }
    |> mapToSignal { update in
        return swipeGramFilterChatListUpdate(account: account, update: update)
    }
}

public func chatListFilterPredicate(filter: ChatListFilterData, accountPeerId: EnginePeer.Id) -> ChatListFilterPredicate {
    var includePeers = Set(filter.includePeers.peers)
    var excludePeers = Set(filter.excludePeers)
    
    if !filter.includePeers.pinnedPeers.isEmpty {
        includePeers.subtract(filter.includePeers.pinnedPeers)
        excludePeers.subtract(filter.includePeers.pinnedPeers)
    }
    
    var includeAdditionalPeerGroupIds: [PeerGroupId] = []
    if !filter.excludeArchived {
        includeAdditionalPeerGroupIds.append(Namespaces.PeerGroup.archive)
    }
    
    // A chat with an unread mention counts as unread, and a muted one as unmuted (the counter index's mention key).
    var messageCounterKind: MessageCounterKind?
    if filter.excludeRead || filter.excludeMuted {
        messageCounterKind = .mention
    }
    return ChatListFilterPredicate(includePeerIds: includePeers, excludePeerIds: excludePeers, pinnedPeerIds: filter.includePeers.pinnedPeers, messageCounterKind: messageCounterKind, includeAdditionalPeerGroupIds: includeAdditionalPeerGroupIds, include: { peer, isMuted, isUnread, isContact, messageTagSummaryResult in
        // Saved Messages is a contact in a folder's chat types, as in TDLib (`DialogFilter::need_dialog`), whether or
        // not the contact list holds the account itself: it enters and leaves that list with each user object the
        // server sends for the account (`updateContacts`), so going by it made the folder's list change with it.
        let isContact = isContact || peer.id == accountPeerId
        if filter.excludeRead {
            var effectiveUnread = isUnread
            if let messageTagSummaryResult = messageTagSummaryResult, messageTagSummaryResult {
                effectiveUnread = true
            }
            if !effectiveUnread {
                return false
            }
        }
        if filter.excludeMuted {
            if isMuted {
                if let messageTagSummaryResult = messageTagSummaryResult, messageTagSummaryResult {
                } else {
                    return false
                }
            }
        }
        if !filter.categories.contains(.contacts) && isContact {
            if let user = peer as? TelegramUser {
                if user.botInfo == nil && !user.flags.contains(.isSupport) {
                    return false
                }
            } else if let _ = peer as? TelegramSecretChat {
                return false
            }
        }
        if !filter.categories.contains(.nonContacts) && !isContact {
            if let user = peer as? TelegramUser {
                if user.botInfo == nil {
                    return false
                }
            } else if let _ = peer as? TelegramSecretChat {
                return false
            }
        }
        if !filter.categories.contains(.bots) {
            if let user = peer as? TelegramUser {
                if user.botInfo != nil || user.flags.contains(.isSupport) {
                    return false
                }
            }
        }
        if !filter.categories.contains(.groups) {
            if let _ = peer as? TelegramGroup {
                return false
            } else if let channel = peer as? TelegramChannel {
                if case .group = channel.info {
                    return false
                }
            } else if let _ = peer as? TelegramCommunity {
                return false
            }
        }
        if !filter.categories.contains(.channels) {
            if let channel = peer as? TelegramChannel {
                if case .broadcast = channel.info {
                    return false
                }
            }
        }
        return true
    })
}

/// The chat list's temporary "Show Unread" mode: the chats of `base` (every chat of the group when nil) that have
/// something unread, a mention included. A folder's own `excludeRead` cannot express it: a folder's included and pinned
/// chats bypass its rules (`ChatListFilterPredicate.includes`), so the mode moves them into the `include` closure,
/// where the unread rule applies to them too. Pinned chats lose their pinned place while the mode is on.
func chatListUnreadOnlyFilterPredicate(base: ChatListFilterPredicate?) -> ChatListFilterPredicate {
    return ChatListFilterPredicate(includePeerIds: Set(), excludePeerIds: base?.excludePeerIds ?? Set(), pinnedPeerIds: [], messageCounterKind: .mention, includeAdditionalPeerGroupIds: base?.includeAdditionalPeerGroupIds ?? [], include: { peer, isMuted, isUnread, isContact, messageTagSummaryResult in
        if !isUnread && messageTagSummaryResult != true {
            return false
        }
        guard let base else {
            return true
        }
        let includePeerId: PeerId
        if let associatedPeerId = peer.associatedPeerId, peer.associatedPeerOverridesIdentity {
            includePeerId = associatedPeerId
        } else {
            includePeerId = peer.id
        }
        if base.pinnedPeerIds.contains(peer.id) || base.includePeerIds.contains(includePeerId) {
            return true
        }
        return base.include(peer, isMuted, isUnread, isContact, messageTagSummaryResult)
    })
}

public func chatListViewForLocation(chatListLocation: ChatListControllerLocation, location: ChatListNodeLocation, account: Account, shouldLoadCanMessagePeer: Bool, unreadOnly: Bool = false, navigationCount: Int = 80) -> Signal<ChatListNodeViewUpdate, NoError> {
    let accountPeerId = account.peerId

    switch chatListLocation {
    case let .chatList(groupId):
        var filterPredicate: ChatListFilterPredicate?
        if let filter = location.filter, case let .filter(_, _, _, data) = filter {
            filterPredicate = chatListFilterPredicate(filter: data, accountPeerId: account.peerId)
        } else {
            filterPredicate = nil
        }
        if unreadOnly {
            filterPredicate = chatListUnreadOnlyFilterPredicate(base: filterPredicate)
        }
        
        switch location {
        case let .initial(count, _):
            let signal: Signal<(ChatListView, ViewUpdateType), NoError>
            signal = account.viewTracker.tailChatListView(groupId: groupId._asGroup(), filterPredicate: filterPredicate, count: count, shouldLoadCanMessagePeer: shouldLoadCanMessagePeer)
            return signal
            |> map { view, updateType -> ChatListNodeViewUpdate in
                return ChatListNodeViewUpdate(list: EngineChatList(view, accountPeerId: accountPeerId), type: updateType, scrollPosition: nil)
            }
            |> mapToSignal { update -> Signal<ChatListNodeViewUpdate, NoError> in
                return chatListNodeViewUpdateWithCommunitySummaries(account: account, update: update)
            }
        case let .navigation(index, _):
            guard case let .chatList(index) = index else {
                return .never()
            }
            var first = true
            return account.viewTracker.aroundChatListView(groupId: groupId._asGroup(), filterPredicate: filterPredicate, index: index, count: navigationCount, shouldLoadCanMessagePeer: shouldLoadCanMessagePeer)
            |> map { view, updateType -> ChatListNodeViewUpdate in
                let genericType: ViewUpdateType
                if first {
                    first = false
                    genericType = ViewUpdateType.UpdateVisible
                } else {
                    genericType = updateType
                }
                return ChatListNodeViewUpdate(list: EngineChatList(view, accountPeerId: accountPeerId), type: genericType, scrollPosition: nil)
            }
            |> mapToSignal { update -> Signal<ChatListNodeViewUpdate, NoError> in
                return chatListNodeViewUpdateWithCommunitySummaries(account: account, update: update)
            }
        case let .scroll(index, sourceIndex, scrollPosition, animated, _):
            guard case let .chatList(index) = index else {
                return .never()
            }
            
            let directionHint: ListViewScrollToItemDirectionHint = sourceIndex > .chatList(index) ? .Down : .Up
            let chatScrollPosition: ChatListNodeViewScrollPosition = .index(index: index, position: scrollPosition, directionHint: directionHint, animated: animated)
            var first = true
            return account.viewTracker.aroundChatListView(groupId: groupId._asGroup(), filterPredicate: filterPredicate, index: index, count: navigationCount, shouldLoadCanMessagePeer: shouldLoadCanMessagePeer)
            |> map { view, updateType -> ChatListNodeViewUpdate in
                let genericType: ViewUpdateType
                let scrollPosition: ChatListNodeViewScrollPosition? = first ? chatScrollPosition : nil
                if first {
                    first = false
                    genericType = ViewUpdateType.UpdateVisible
                } else {
                    genericType = updateType
                }
                return ChatListNodeViewUpdate(list: EngineChatList(view, accountPeerId: accountPeerId), type: genericType, scrollPosition: scrollPosition)
            }
            |> mapToSignal { update -> Signal<ChatListNodeViewUpdate, NoError> in
                return chatListNodeViewUpdateWithCommunitySummaries(account: account, update: update)
            }
        }
    case let .forum(peerId):
        let viewKey: PostboxViewKey = .messageHistoryThreadIndex(
            id: peerId,
            summaryComponents: ChatListEntrySummaryComponents(counterKinds: [.mention, .reaction, .pollVote])
        )
        
        let readStateKey: PostboxViewKey = .combinedReadState(peerId: peerId, handleThreads: false)
        
        var isFirst = false
        return account.postbox.combinedView(keys: [viewKey, readStateKey])
        |> map { views -> ChatListNodeViewUpdate in
            guard let view = views.views[viewKey] as? MessageHistoryThreadIndexView else {
                preconditionFailure()
            }
            guard let readStateView = views.views[readStateKey] as? CombinedReadStateView else {
                preconditionFailure()
            }
            
            var maxReadId: Int32 = 0
            if let state = readStateView.state?.states.first(where: { $0.0 == Namespaces.Message.Cloud }) {
                if case let .idBased(maxIncomingReadId, _, _, _, _) = state.1 {
                    maxReadId = maxIncomingReadId
                }
            }
            
            var items: [EngineChatList.Item] = []
            for item in view.items {
                guard let peer = view.peer else {
                    continue
                }
                guard let data = item.info.get(MessageHistoryThreadData.self) else {
                    continue
                }
                
                let defaultPeerNotificationSettings: TelegramPeerNotificationSettings = (view.peerNotificationSettings as? TelegramPeerNotificationSettings) ?? .defaultSettings
                
                var hasUnseenMentions = false
                
                var isMuted = false
                switch data.notificationSettings.muteState {
                case .muted:
                    isMuted = true
                case .unmuted:
                    isMuted = false
                case .default:
                    if case .default = data.notificationSettings.muteState {
                        if case .muted = defaultPeerNotificationSettings.muteState {
                            isMuted = true
                        }
                    }
                }
                
                // The topic's counter keys (a local read has already left them).
                hasUnseenMentions = (item.messageCounters[.mention]?.count ?? 0) > 0
                let hasUnseenReactions = (item.messageCounters[.reaction]?.count ?? 0) > 0
                let hasUnseenPollVotes = (item.messageCounters[.pollVote]?.count ?? 0) > 0
                
                let pinnedIndex: EngineChatList.Item.PinnedIndex
                if let index = item.pinnedIndex {
                    pinnedIndex = .index(index)
                } else {
                    pinnedIndex = .none
                }
                
                var topicMaxIncomingReadId = data.maxIncomingReadId
                if data.maxIncomingReadId == 0 && maxReadId != 0 && Int64(maxReadId) <= item.id {
                    topicMaxIncomingReadId = max(topicMaxIncomingReadId, maxReadId)
                }
                
                let readCounters = EnginePeerReadCounters(state: CombinedPeerReadState(states: [(Namespaces.Message.Cloud, .idBased(maxIncomingReadId: topicMaxIncomingReadId, maxOutgoingReadId: data.maxOutgoingReadId, maxKnownId: 1, count: data.incomingUnreadCount, markedUnread: false))]), isMuted: false)
                
                var draft: EngineChatList.Draft?
                if let embeddedState = item.embeddedInterfaceState, let _ = embeddedState.overrideChatTimestamp {
                    if let opaqueState = _internal_decodeStoredChatInterfaceState(state: embeddedState) {
                        if let text = opaqueState.synchronizeableInputState?.text {
                            draft = EngineChatList.Draft(text: text, entities: opaqueState.synchronizeableInputState?.entities ?? [])
                        }
                    }
                }
                
                items.append(EngineChatList.Item(
                    id: .forum(item.id),
                    index: .forum(pinnedIndex: pinnedIndex, timestamp: item.index.timestamp, threadId: item.id, namespace: item.index.id.namespace, id: item.index.id.id),
                    messages: item.topMessage.flatMap { [EngineMessage($0)] } ?? [],
                    readCounters: readCounters,
                    isMuted: isMuted,
                    draft: draft,
                    threadData: data,
                    renderedPeer: EngineRenderedPeer(peer: EnginePeer(peer)),
                    presence: nil,
                    hasUnseenMentions: hasUnseenMentions,
                    hasUnseenReactions: hasUnseenReactions,
                    hasUnseenPollVotes: hasUnseenPollVotes,
                    forumTopicData: nil,
                    topForumTopicItems: [],
                    hasFailed: false,
                    isContact: false,
                    autoremoveTimeout: nil,
                    storyStats: nil,
                    displayAsTopicList: false,
                    isPremiumRequiredToMessage: false,
                    mediaDraftContentType: nil
                ))
            }
            
            let list = EngineChatList(
                items: items.reversed(),
                groupItems: [],
                additionalItems: [],
                hasEarlier: false,
                hasLater: false,
                isLoading: view.isLoading
            )
            
            let type: ViewUpdateType
            if isFirst {
                type = .Initial
            } else {
                type = .Generic
            }
            isFirst = false
            return ChatListNodeViewUpdate(list: list, type: type, scrollPosition: nil)
        }
    case let .savedMessagesChats(peerId):
        let viewKey: PostboxViewKey = .savedMessagesIndex(peerId: peerId)
        let interfaceStateKey: PostboxViewKey = .chatInterfaceState(peerId: peerId)
        
        var isFirst = true
        return account.postbox.combinedView(keys: [viewKey, interfaceStateKey])
        |> map { views -> ChatListNodeViewUpdate in
            guard let view = views.views[viewKey] as? MessageHistorySavedMessagesIndexView else {
                preconditionFailure()
            }
            
            var draft: EngineChatList.Draft?
            if let interfaceStateView = views.views[interfaceStateKey] as? ChatInterfaceStateView {
                if let embeddedState = interfaceStateView.value, let _ = embeddedState.overrideChatTimestamp {
                    if let opaqueState = _internal_decodeStoredChatInterfaceState(state: embeddedState) {
                        if let text = opaqueState.synchronizeableInputState?.text {
                            draft = EngineChatList.Draft(text: text, entities: opaqueState.synchronizeableInputState?.entities ?? [])
                        }
                    }
                }
            }
             
            var items: [EngineChatList.Item] = []
            for item in view.items {
                guard let sourcePeer = item.peer else {
                    continue
                }
                
                let sourceId = PeerId(item.id)
                
                var messages: [EngineMessage] = []
                if let topMessage = item.topMessage {
                    messages.append(EngineMessage(topMessage))
                }
                
                let mappedMessageIndex = MessageIndex(id: MessageId(peerId: sourceId, namespace: item.index.id.namespace, id: item.index.id.id), timestamp: item.index.timestamp)
                
                let readCounters = EnginePeerReadCounters(state: CombinedPeerReadState(states: [(Namespaces.Message.Cloud, .idBased(maxIncomingReadId: 0, maxOutgoingReadId: 0, maxKnownId: 0, count: Int32(item.unreadCount), markedUnread: item.markedUnread))]), isMuted: false)
                
                var itemDraft: EngineChatList.Draft?
                if let embeddedState = item.embeddedInterfaceState, let _ = embeddedState.overrideChatTimestamp {
                    if let opaqueState = _internal_decodeStoredChatInterfaceState(state: embeddedState) {
                        if let text = opaqueState.synchronizeableInputState?.text {
                            itemDraft = EngineChatList.Draft(text: text, entities: opaqueState.synchronizeableInputState?.entities ?? [])
                        }
                    }
                }
                
                items.append(EngineChatList.Item(
                    id: .chatList(sourceId),
                    index: .chatList(ChatListIndex(pinningIndex: item.pinnedIndex.flatMap(UInt16.init), messageIndex: mappedMessageIndex)),
                    messages: messages,
                    readCounters: readCounters,
                    isMuted: false,
                    draft: sourceId == accountPeerId ? draft : itemDraft,
                    threadData: nil,
                    renderedPeer: EngineRenderedPeer(peer: EnginePeer(sourcePeer)),
                    presence: nil,
                    hasUnseenMentions: false,
                    hasUnseenReactions: false,
                    hasUnseenPollVotes: false,
                    forumTopicData: nil,
                    topForumTopicItems: [],
                    hasFailed: false,
                    isContact: false,
                    autoremoveTimeout: nil,
                    storyStats: nil,
                    displayAsTopicList: false,
                    isPremiumRequiredToMessage: false,
                    mediaDraftContentType: nil
                ))
            }
            
            let list = EngineChatList(
                items: items.reversed(),
                groupItems: [],
                additionalItems: [],
                hasEarlier: false,
                hasLater: false,
                isLoading: view.isLoading
            )
            
            let type: ViewUpdateType
            if isFirst {
                type = .Initial
            } else {
                type = .Generic
            }
            isFirst = false
            return ChatListNodeViewUpdate(list: list, type: type, scrollPosition: nil)
        }
    }
}

/// Marks every chat of `groupId` (and of the groups the folder also includes) read, within `filter` when given: the
/// selection toolbar's Read All and a folder's Read All, on both chat list screens.
public func chatListMarkAllChatsRead(context: AccountContext, groupId: EngineChatList.Group, filter: ChatListFilter?) -> Signal<Never, NoError> {
    let filterPredicate: ChatListFilterPredicate?
    if let filter, case let .filter(_, _, _, data) = filter {
        filterPredicate = chatListFilterPredicate(filter: data, accountPeerId: context.account.peerId)
    } else {
        filterPredicate = nil
    }
    var markItems: [(groupId: EngineChatList.Group, filterPredicate: ChatListFilterPredicate?)] = []
    markItems.append((groupId, filterPredicate))
    if let filterPredicate = filterPredicate {
        for additionalGroupId in filterPredicate.includeAdditionalPeerGroupIds {
            markItems.append((EngineChatList.Group(additionalGroupId), filterPredicate))
        }
    }
    return context.engine.messages.markAllChatsAsReadInteractively(items: markItems)
}

/// Whether every chat of a folder is muted, and the chats (`ChatListControllerImpl.tabContextGesture`'s Mute All /
/// Unmute All); nil for a folder that is gone.
public func chatListFolderPeersMuteState(context: AccountContext, filterId: Int32?) -> Signal<(areMuted: Bool, peerIds: [EnginePeer.Id])?, NoError> {
    return context.engine.peers.currentChatListFilters()
    |> take(1)
    |> mapToSignal { filters -> Signal<(areMuted: Bool, peerIds: [EnginePeer.Id])?, NoError> in
        guard let filter = filters.first(where: { $0.id == filterId }) else {
            return .single(nil)
        }
        guard case let .filter(_, _, _, data) = filter else {
            return .single(nil)
        }

        let filterPredicate: ChatListFilterPredicate = chatListFilterPredicate(filter: data, accountPeerId: context.account.peerId)
        return context.engine.peers.getChatListPeers(filterPredicate: filterPredicate)
        |> mapToSignal { peers -> Signal<(areMuted: Bool, peerIds: [EnginePeer.Id])?, NoError> in
            let peerIds = peers.map(\.id)
            return context.engine.data.get(
                EngineDataMap(peerIds.map(TelegramEngine.EngineData.Item.Peer.NotificationSettings.init(id:))),
                TelegramEngine.EngineData.Item.NotificationSettings.Global()
            )
            |> map { list, globalSettings -> (areMuted: Bool, peerIds: [EnginePeer.Id])? in
                for peer in peers {
                    switch list[peer.id]?.muteState {
                    case .unmuted:
                        return (false, peerIds)
                    case .default:
                        let globalValue: EngineGlobalNotificationSettings.CategorySettings
                        switch peer {
                        case .user, .secretChat:
                            globalValue = globalSettings.privateChats
                        case .legacyGroup:
                            globalValue = globalSettings.groupChats
                        case let .channel(channel):
                            if case .broadcast = channel.info {
                                globalValue = globalSettings.channels
                            } else {
                                globalValue = globalSettings.groupChats
                            }
                        case .community:
                            globalValue = globalSettings.channels
                        }
                        if globalValue.enabled {
                            return (false, peerIds)
                        }
                    default:
                        break
                    }
                }
                return (true, peerIds)
            }
        }
    }
}
