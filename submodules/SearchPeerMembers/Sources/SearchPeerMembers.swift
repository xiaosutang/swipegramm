import Foundation
import TelegramCore
import SwiftSignalKit
import AccountContext
import Postbox
import StringTransliteration

private func isSwipeGramUsernameQuery(_ query: String) -> Bool {
    guard query.count >= 4 else {
        return false
    }
    for scalar in query.unicodeScalars {
        let value = scalar.value
        let isDigit = value >= 48 && value <= 57
        let isUpper = value >= 65 && value <= 90
        let isLower = value >= 97 && value <= 122
        if !(isDigit || isUpper || isLower || value == 95) {
            return false
        }
    }
    return true
}

private func swipeGramPeerHasExactUsername(_ peer: EnginePeer, query: String) -> Bool {
    guard case let .user(user) = peer else {
        return false
    }
    let normalized = query.lowercased()
    if let username = user.username, username.lowercased() == normalized {
        return true
    }
    return user.usernames.contains(where: { $0.username.lowercased() == normalized })
}

private func swipeGramPeerMatchesUsername(_ peer: EnginePeer, query: String) -> Bool {
    guard case let .user(user) = peer else {
        return false
    }
    let normalized = query.lowercased()
    if let username = user.username {
        let lower = username.lowercased()
        if lower == normalized || lower.hasPrefix(normalized) {
            return true
        }
    }
    return user.usernames.contains(where: { username in
        let lower = username.username.lowercased()
        return lower == normalized || lower.hasPrefix(normalized)
    })
}

private func swipeGramLocalPeerCandidates(context: AccountContext, query: String) -> Signal<[EnginePeer], NoError> {
    return context.account.postbox.transaction { transaction -> [EnginePeer] in
        var seen = Set<EnginePeer.Id>()
        var peers: [EnginePeer] = []
        for peerId in transaction.swipeGramSearchLocalPeerIds(query: query) {
            guard peerId.namespace == Namespaces.Peer.CloudUser, seen.insert(peerId).inserted else {
                continue
            }
            if let peer = transaction.getPeer(peerId) {
                let enginePeer = EnginePeer(peer)
                if case .user = enginePeer {
                    peers.append(enginePeer)
                }
            }
        }
        peers.sort { lhs, rhs in
            let lhsExact = swipeGramPeerHasExactUsername(lhs, query: query)
            let rhsExact = swipeGramPeerHasExactUsername(rhs, query: query)
            if lhsExact != rhsExact {
                return lhsExact
            }
            return false
        }
        return peers
    }
}

private func swipeGramVerifiedMembers(context: AccountContext, peerId: EnginePeer.Id, candidates: [EnginePeer], existing: [EnginePeer]) -> Signal<[EnginePeer], NoError> {
    var seen = Set(existing.map { $0.id })
    var unique: [EnginePeer] = []
    for peer in candidates {
        if seen.insert(peer.id).inserted {
            unique.append(peer)
        }
    }
    if unique.isEmpty {
        return .single(existing)
    }
    let limited = Array(unique.prefix(8))
    if peerId.namespace == Namespaces.Peer.CloudChannel {
        let signals: [Signal<EnginePeer?, NoError>] = limited.map { peer in
            return context.engine.peers.fetchChannelParticipant(peerId: peerId, participantId: peer.id)
            |> map { participant -> EnginePeer? in
                if participant != nil {
                    return peer
                }
                return nil
            }
        }
        return combineLatest(signals)
        |> map { values in
            return existing + values.compactMap { $0 }
        }
    } else {
        return .single(existing)
    }
}

public enum SearchPeerMembersScope {
    case memberSuggestion
    case mention
}

public func searchPeerMembers(context: AccountContext, peerId: EnginePeer.Id, chatLocation: ChatLocation, query: String, scope: SearchPeerMembersScope) -> Signal<[EnginePeer], NoError> {
    let trimmedQuery = query.trimmingCharacters(in: .whitespacesAndNewlines)
    let usernameQuery = trimmedQuery.hasPrefix("@") ? String(trimmedQuery.dropFirst()) : trimmedQuery
    let normalizedQuery = usernameQuery.lowercased()
    let transformedQuery = postboxTransformedString(normalizedQuery as NSString, true, false) ?? normalizedQuery
    
    if peerId.namespace == Namespaces.Peer.CloudChannel {
        return context.engine.data.get(
            TelegramEngine.EngineData.Item.Peer.ParticipantCount(id: peerId)
        )
        |> mapToSignal { participantCount -> Signal<([EnginePeer], Bool), NoError> in
            if case .peer = chatLocation, let memberCount = participantCount, memberCount <= 64 {
                return Signal { subscriber in
                    let (disposable, _) = context.peerChannelMemberCategoriesContextsManager.recent(engine: context.engine, accountPeerId: context.account.peerId, peerId: peerId, searchQuery: nil, requestUpdate: true, count: 200, updated: { state in
                        if case .ready = state.loadingState {
                            subscriber.putNext((state.list.compactMap { participant -> EnginePeer? in
                                if participant.peer.isDeleted {
                                    return nil
                                }
                                if normalizedQuery.isEmpty {
                                    return participant.peer
                                } else {
                                    if participant.peer.indexName.matchesByTokens(normalizedQuery) || participant.peer.indexName.matchesByTokens(transformedQuery) {
                                        return participant.peer
                                    }
                                    if swipeGramPeerMatchesUsername(participant.peer, query: normalizedQuery) || swipeGramPeerMatchesUsername(participant.peer, query: transformedQuery) {
                                        return participant.peer
                                    }
                                    return nil
                                }
                            }, true))
                        }
                    })
                    
                    return ActionDisposable {
                        disposable.dispose()
                    }
                }
                |> runOn(Queue.mainQueue())
            }
            
            return Signal { subscriber in
                switch chatLocation {
                case .peer:
                    let (disposable, _) = context.peerChannelMemberCategoriesContextsManager.recent(engine: context.engine, accountPeerId: context.account.peerId, peerId: peerId, searchQuery: normalizedQuery.isEmpty ? nil : normalizedQuery, count: 200, updated: { state in
                        if case .ready = state.loadingState {
                            subscriber.putNext((state.list.compactMap { participant in
                                if participant.peer.isDeleted {
                                    return nil
                                }
                                return participant.peer
                            }, true))
                        }
                    })
                    
                    return ActionDisposable {
                        disposable.dispose()
                    }
                case let .replyThread(replyThreadMessage):
                    switch scope {
                    case .memberSuggestion:
                        let (disposable, _) = context.peerChannelMemberCategoriesContextsManager.recent(engine: context.engine, accountPeerId: context.account.peerId, peerId: peerId, searchQuery: normalizedQuery.isEmpty ? nil : normalizedQuery, count: 200, updated: { state in
                            if case .ready = state.loadingState {
                                subscriber.putNext((state.list.compactMap { participant in
                                    if participant.peer.isDeleted {
                                        return nil
                                    }
                                    return participant.peer
                                }, true))
                            }
                        })

                        return ActionDisposable {
                            disposable.dispose()
                        }
                    case .mention:
                        let (disposable, _) = context.peerChannelMemberCategoriesContextsManager.mentions(engine: context.engine, accountPeerId: context.account.peerId, peerId: peerId, threadMessageId: EngineMessage.Id(peerId: replyThreadMessage.peerId, namespace: Namespaces.Message.Cloud, id: Int32(clamping: replyThreadMessage.threadId)), searchQuery: normalizedQuery.isEmpty ? nil : normalizedQuery, updated: { state in
                            if case .ready = state.loadingState {
                                subscriber.putNext((state.list.compactMap { participant in
                                    if participant.peer.isDeleted {
                                        return nil
                                    }
                                    return participant.peer
                                }, true))
                            }
                        })

                        return ActionDisposable {
                            disposable.dispose()
                        }
                    }
                case .customChatContents:
                    subscriber.putNext(([], true))
                    
                    return ActionDisposable {
                    }
                }
            } |> runOn(Queue.mainQueue())
        }
        |> mapToSignal { result, isReady -> Signal<[EnginePeer], NoError> in
            switch scope {
            case .mention:
                return .single(result)
            case .memberSuggestion:
                let hasUsernameMatch = result.contains { peer in
                    swipeGramPeerHasExactUsername(peer, query: normalizedQuery)
                }
                let resolveSignal: Signal<[EnginePeer], NoError>
                if !normalizedQuery.isEmpty && !hasUsernameMatch && isSwipeGramUsernameQuery(normalizedQuery) {
                    resolveSignal = context.engine.peers.resolvePeerByName(name: normalizedQuery, referrer: nil)
                    |> map { resolved -> [EnginePeer] in
                        if case let .result(peer?) = resolved, case .user = peer {
                            return [peer]
                        }
                        return []
                    }
                } else {
                    resolveSignal = .single([])
                }
                let localSignal: Signal<[EnginePeer], NoError> = normalizedQuery.isEmpty ? .single([]) : swipeGramLocalPeerCandidates(context: context, query: normalizedQuery)
                let baseResult: Signal<[EnginePeer], NoError> = combineLatest(resolveSignal, localSignal)
                |> map { resolved, local -> [EnginePeer] in
                    var seen = Set<EnginePeer.Id>()
                    var peers: [EnginePeer] = []
                    for peer in resolved + local {
                        if seen.insert(peer.id).inserted {
                            peers.append(peer)
                        }
                    }
                    return peers
                }
                |> mapToSignal { candidates in
                    return swipeGramVerifiedMembers(context: context, peerId: peerId, candidates: candidates, existing: result)
                }
                return baseResult
                |> mapToSignal { result -> Signal<[EnginePeer], NoError> in
                    return context.engine.data.get(
                        TelegramEngine.EngineData.Item.Peer.Peer(id: peerId)
                    )
                    |> map { peer -> [EnginePeer] in
                        var result = result
                        if isReady {
                            if case let .channel(channel) = peer, case .group = channel.info {
                                var matches = false
                                if normalizedQuery.isEmpty {
                                    matches = true
                                } else {
                                    if channel.indexName.matchesByTokens(normalizedQuery) || channel.indexName.matchesByTokens(transformedQuery) {
                                        matches = true
                                    }
                                    if let addressName = channel.addressName {
                                        let lower = addressName.lowercased()
                                        if lower == normalizedQuery || lower == transformedQuery || lower.hasPrefix(normalizedQuery) || lower.hasPrefix(transformedQuery) {
                                            matches = true
                                        }
                                    }
                                }
                                if matches {
                                    result.insert(.channel(channel), at: 0)
                                }
                            }
                        }
                        return result
                    }
                }
            }
        }
    } else {
        let transliteratedPeers: Signal<[EnginePeer], NoError>
        if transformedQuery != normalizedQuery {
            transliteratedPeers = context.engine.peers.searchGroupMembers(peerId: peerId, query: transformedQuery)
        } else {
            transliteratedPeers = .single([])
        }
        
        return combineLatest(
            context.engine.peers.searchGroupMembers(peerId: peerId, query: normalizedQuery),
            transliteratedPeers
        )
        |> map { peers, transliteratedPeers -> [EnginePeer] in
            var existingPeerIds = Set<EnginePeer.Id>()
            var result = peers
            for peer in peers {
                existingPeerIds.insert(peer.id)
            }
            for peer in transliteratedPeers {
                if !existingPeerIds.contains(peer.id) {
                    result.append(peer)
                }
            }
            return result
        }
    }
}
