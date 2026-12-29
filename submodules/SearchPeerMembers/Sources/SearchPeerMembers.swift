import Foundation
import TelegramCore
import SwiftSignalKit
import AccountContext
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
                    let (disposable, _) = context.peerChannelMemberCategoriesContextsManager.recent(engine: context.engine, accountPeerId: context.account.peerId, peerId: peerId, searchQuery: nil, requestUpdate: false, updated: { state in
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
                                    if let addressName = participant.peer.addressName {
                                        let lower = addressName.lowercased()
                                        if lower == normalizedQuery || lower == transformedQuery || lower.hasPrefix(normalizedQuery) || lower.hasPrefix(transformedQuery) {
                                            return participant.peer
                                        }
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
                case let .peer(peerId):
                    let (disposable, _) = context.peerChannelMemberCategoriesContextsManager.recent(engine: context.engine, accountPeerId: context.account.peerId, peerId: peerId, searchQuery: normalizedQuery.isEmpty ? nil : normalizedQuery, updated: { state in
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
                let baseResult: Signal<[EnginePeer], NoError>
                let hasUsernameMatch = result.contains { peer in
                    if let addressName = peer.addressName?.lowercased(), addressName == normalizedQuery {
                        return true
                    }
                    return false
                }
                if !normalizedQuery.isEmpty && !hasUsernameMatch && isSwipeGramUsernameQuery(normalizedQuery) {
                    baseResult = context.engine.peers.resolvePeerByName(name: normalizedQuery, referrer: nil)
                    |> mapToSignal { resolved -> Signal<[EnginePeer], NoError> in
                        guard case let .result(peer?) = resolved, case .user = peer, !result.contains(where: { $0.id == peer.id }) else {
                            return .single(result)
                        }
                        if peerId.namespace == Namespaces.Peer.CloudChannel {
                            return context.engine.peers.fetchChannelParticipant(peerId: peerId, participantId: peer.id)
                            |> map { participant in
                                if participant != nil {
                                    return result + [peer]
                                }
                                return result
                            }
                        }
                        return .single(result)
                    }
                } else {
                    baseResult = .single(result)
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
