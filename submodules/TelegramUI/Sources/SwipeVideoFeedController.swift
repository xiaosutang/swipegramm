import Foundation
import UIKit
import AsyncDisplayKit
import Display
import SwiftSignalKit
import Postbox
import TelegramCore
import AccountContext
import TelegramPresentationData
import SaveToCameraRoll
import UndoUI

public final class SwipeVideoFeedController: ViewController, UICollectionViewDataSource, UICollectionViewDelegateFlowLayout {
    private let context: AccountContext
    private let sourceStore: SwipeVideoSourceStore
    private let mode: SwipeVideoFeedMode
    private let likedStore: SwipeLikedVideoStore
    private let favoriteStore: SwipeFavoriteStore
    private let loader: SwipeVideoFeedLoader
    private var pendingStartMessageId: MessageId?
    private var presentationData: PresentationData
    private var presentationDataDisposable: Disposable?

    private let collectionView: UICollectionView
    private lazy var overlayView: SwipeVideoFeedOverlayView = {
        let overlayView = SwipeVideoFeedOverlayView()
        overlayView.onBack = { [weak self] in
            if let navigationController = self?.navigationController {
                let _ = navigationController.popViewController(animated: true)
            } else {
                self?.dismiss(animated: true, completion: nil)
            }
        }
        overlayView.onToggleFullscreen = { [weak self] in
            self?.handleToggleFullscreen()
        }
        overlayView.onSourceTap = { [weak self] in
            self?.openSourceManagement()
        }
        overlayView.onLike = { [weak self] in
            self?.handleLike()
        }
        overlayView.onFavorite = { [weak self] in
            self?.handleFavorite()
        }
        overlayView.onComment = { [weak self] in
            self?.handleComment()
        }
        overlayView.onSave = { [weak self] in
            self?.handleSave()
        }
        return overlayView
    }()
    private let emptyLabel = UILabel()
    private let refreshControl = UIRefreshControl()

    private var items: [SwipeVideoItem] = []
    private var currentIndex: Int = 0
    private var isAppeared: Bool = false
    private var hasStartedLoading: Bool = false
    private var lastLayoutSize: CGSize = .zero
    private var orientationMessageId: MessageId?
    private var isChromeHidden: Bool = false
    private var lastTripleTapTimestamp: CFTimeInterval = 0.0
    private var isUpdatingLayoutForRotation: Bool = false
    private var watchGeneration: Int = 0

    private var likeOverrides: [MessageId: Bool] = [:]
    private var savedMessageIds = Set<MessageId>()
    private var saveProgress: [MessageId: Float] = [:]
    private var saveDisposables: [MessageId: Disposable] = [:]
    private let actionDisposable = MetaDisposable()

    public init(context: AccountContext, mode: SwipeVideoFeedMode = .sources, startMessageId: MessageId? = nil) {
        self.context = context
        self.sourceStore = SwipeVideoSourceStore(accountId: context.account.id.int64)
        self.mode = mode
        self.pendingStartMessageId = startMessageId
        self.presentationData = context.sharedContext.currentPresentationData.with { $0 }
        let likedStore = SwipeLikedVideoStore(context: context)
        self.likedStore = likedStore
        self.favoriteStore = SwipeFavoriteStore(context: context)
        self.loader = SwipeVideoFeedLoader(context: context, mode: mode, likedStore: likedStore)

        let layout = UICollectionViewFlowLayout()
        layout.scrollDirection = .vertical
        layout.minimumLineSpacing = 0.0
        layout.minimumInteritemSpacing = 0.0
        layout.sectionInset = .zero
        self.collectionView = UICollectionView(frame: .zero, collectionViewLayout: layout)

        super.init(navigationBarPresentationData: nil)

        self.statusBar.statusBarStyle = .White
        self.supportedOrientations = ViewControllerSupportedOrientations(regularSize: .portrait, compactSize: .portrait)
        switch mode {
        case .sources:
            self.title = "短视频"
        case let .liked(monthStart):
            self.title = monthStart.map { SwipeLikedVideoStore.monthTitle(for: $0) } ?? "点赞的视频"
        case let .peer(_, _, title):
            self.title = title
        }

        self.tabBarItem.title = "短视频"
        let icon = UIImage(systemName: "play.rectangle.fill", withConfiguration: UIImage.SymbolConfiguration(pointSize: 27.0, weight: .medium))?.withRenderingMode(.alwaysTemplate)
        self.tabBarItem.image = icon
        self.tabBarItem.selectedImage = icon

        self.collectionView.dataSource = self
        self.collectionView.delegate = self
        self.collectionView.register(SwipeVideoFeedCell.self, forCellWithReuseIdentifier: "cell")
        self.collectionView.allowsSelection = false
        self.collectionView.isPagingEnabled = true
        self.collectionView.showsVerticalScrollIndicator = false
        self.collectionView.showsHorizontalScrollIndicator = false
        self.collectionView.contentInsetAdjustmentBehavior = .never
        self.collectionView.backgroundColor = .black
        self.collectionView.alwaysBounceVertical = true
        self.collectionView.refreshControl = self.refreshControl
        self.refreshControl.addTarget(self, action: #selector(self.handleRefresh), for: .valueChanged)

        let singleTap = UITapGestureRecognizer(target: self, action: #selector(self.handleSingleTap(_:)))
        let doubleTap = UITapGestureRecognizer(target: self, action: #selector(self.handleDoubleTap(_:)))
        doubleTap.numberOfTapsRequired = 2
        let tripleTap = UITapGestureRecognizer(target: self, action: #selector(self.handleTripleTap(_:)))
        tripleTap.numberOfTapsRequired = 3
        singleTap.require(toFail: doubleTap)
        singleTap.require(toFail: tripleTap)
        doubleTap.require(toFail: tripleTap)
        self.collectionView.addGestureRecognizer(tripleTap)
        self.collectionView.addGestureRecognizer(doubleTap)
        self.collectionView.addGestureRecognizer(singleTap)

        self.emptyLabel.textAlignment = .center
        self.emptyLabel.numberOfLines = 0
        self.emptyLabel.font = .systemFont(ofSize: 16.0, weight: .medium)
        self.emptyLabel.textColor = .white
        self.emptyLabel.isHidden = true

        self.loader.onUpdate = { [weak self] isReload in
            self?.handleLoaderUpdate(isReload: isReload)
        }
        self.loader.onLoadingChanged = { [weak self] loading in
            guard let self else {
                return
            }
            if !loading {
                self.refreshControl.endRefreshing()
            }
        }

        self.presentationDataDisposable = (context.sharedContext.presentationData
        |> deliverOnMainQueue).startStrict(next: { [weak self] presentationData in
            guard let self else {
                return
            }
            if presentationData.theme !== self.presentationData.theme {
                self.presentationData = presentationData
                self.statusBar.statusBarStyle = self.isChromeHidden ? .Hide : .White
                if self.isNodeLoaded {
                    self.overlayView.updatePresentationData(presentationData)
                }
            }
        })
    }

    required init(coder aDecoder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    deinit {
        self.presentationDataDisposable?.dispose()
        self.actionDisposable.dispose()
        for disposable in self.saveDisposables.values {
            disposable.dispose()
        }
    }

    override public func loadDisplayNode() {
        let node = ASDisplayNode()
        node.backgroundColor = .black
        self.displayNode = node
        self.displayNode.view.addSubview(self.collectionView)
        self.displayNode.view.addSubview(self.emptyLabel)
        self.overlayView.updatePresentationData(self.presentationData)
        self.overlayView.setSourceButtonHidden(!self.mode.isSources)
        self.displayNode.view.addSubview(self.overlayView)
        self.displayNodeDidLoad()

        self.updateEmptyState()
        self.collectionView.reloadData()
        self.updateOverlayForCurrentItem()
    }

    override public func containerLayoutUpdated(_ layout: ContainerViewLayout, transition: ContainedViewLayoutTransition) {
        super.containerLayoutUpdated(layout, transition: transition)

        let bounds = CGRect(origin: CGPoint(), size: layout.size)
        let sizeChanged = self.lastLayoutSize != layout.size
        let targetIndex = max(0, min(self.items.count - 1, self.currentIndex))
        if sizeChanged && self.lastLayoutSize != .zero && !self.items.isEmpty {
            self.isUpdatingLayoutForRotation = true
        }
        transition.updateFrame(node: self.displayNode, frame: bounds)
        self.collectionView.frame = bounds
        self.emptyLabel.frame = bounds
        self.overlayView.frame = bounds
        var overlayInsets = layout.safeInsets
        overlayInsets.bottom = layout.safeInsets.bottom + 16.0
        self.overlayView.safeInsets = overlayInsets
        self.overlayView.isFullscreenLandscape = layout.size.width > layout.size.height

        if sizeChanged {
            self.lastLayoutSize = layout.size
            if let flowLayout = self.collectionView.collectionViewLayout as? UICollectionViewFlowLayout {
                flowLayout.itemSize = layout.size
                flowLayout.invalidateLayout()
            }
            self.collectionView.layoutIfNeeded()
            self.collectionView.setContentOffset(CGPoint(x: 0.0, y: CGFloat(targetIndex) * layout.size.height), animated: false)
            self.currentIndex = targetIndex
            if self.isUpdatingLayoutForRotation {
                DispatchQueue.main.async { [weak self] in
                    self?.isUpdatingLayoutForRotation = false
                }
            }
        }
    }

    override public func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)

        self.isAppeared = false
        self.watchGeneration += 1
        self.pausePlayback()
        self.resetOrientationToPortrait()
        self.overlayView.hidePlaybackIndicator()
        self.setChromeHidden(false)
    }

    override public func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)

        self.isAppeared = true
        if !self.hasStartedLoading {
            self.hasStartedLoading = true
            if self.mode.isSources {
                self.loader.setSources(self.sourceStore.peerIds)
            }
            self.loader.reload()
        }
        self.updatePlaybackState()
        self.updateOverlayForCurrentItem()
    }

    @objc private func handleRefresh() {
        self.hasStartedLoading = true
        self.likeOverrides.removeAll()
        self.savedMessageIds.removeAll()
        self.saveProgress.removeAll()
        self.overlayView.hidePlaybackIndicator()
        for disposable in self.saveDisposables.values {
            disposable.dispose()
        }
        self.saveDisposables.removeAll()
        if self.mode.isSources {
            self.loader.setSources(self.sourceStore.peerIds)
        }
        self.loader.reload()
    }

    private func handleLoaderUpdate(isReload: Bool) {
        let oldCount = self.items.count
        self.items = self.loader.items
        if isReload {
            self.likeOverrides.removeAll()
            self.savedMessageIds.removeAll()
            self.saveProgress.removeAll()
            self.overlayView.hidePlaybackIndicator()
            for disposable in self.saveDisposables.values {
                disposable.dispose()
            }
            self.saveDisposables.removeAll()
            self.currentIndex = 0
            self.collectionView.reloadData()
            self.collectionView.setContentOffset(CGPoint(x: 0.0, y: 0.0), animated: false)
            self.refreshControl.endRefreshing()
            if let pendingStartMessageId = self.pendingStartMessageId, let index = self.items.firstIndex(where: { $0.messageId == pendingStartMessageId }) {
                self.pendingStartMessageId = nil
                self.currentIndex = index
                self.collectionView.layoutIfNeeded()
                let pageHeight = max(1.0, self.collectionView.bounds.height)
                self.collectionView.setContentOffset(CGPoint(x: 0.0, y: CGFloat(index) * pageHeight), animated: false)
            }
        } else if oldCount > 0 && self.items.count > oldCount {
            let indexPaths = (oldCount ..< self.items.count).map { IndexPath(item: $0, section: 0) }
            self.collectionView.performBatchUpdates({
                self.collectionView.insertItems(at: indexPaths)
            }, completion: nil)
        } else if oldCount == 0 && !self.items.isEmpty {
            self.collectionView.reloadData()
        }
        self.updateEmptyState()
        self.updatePlaybackState()
        self.updateOverlayForCurrentItem()
    }

    private func updateEmptyState() {
        let isEmpty = self.items.isEmpty
        self.emptyLabel.isHidden = !isEmpty
        if isEmpty {
            switch self.mode {
            case .sources:
                if self.sourceStore.peerIds.isEmpty {
                    self.emptyLabel.text = "还没有视频来源\n点击右上角按钮添加 Bot、频道或群组"
                } else if self.loader.isLoading {
                    self.emptyLabel.text = "正在加载视频..."
                } else {
                    self.emptyLabel.text = "所选来源暂时没有视频\n下拉可刷新"
                }
            case .liked:
                if self.likedStore.items.isEmpty {
                    self.emptyLabel.text = "还没有点赞的视频\n在短视频中点赞后会出现在这里"
                } else if self.loader.isLoading {
                    self.emptyLabel.text = "正在加载视频..."
                } else {
                    self.emptyLabel.text = "点赞的视频暂时无法加载\n下拉可刷新"
                }
            case .peer:
                if self.loader.isLoading {
                    self.emptyLabel.text = "正在加载视频..."
                } else {
                    self.emptyLabel.text = "这里暂时没有视频\n下拉可刷新"
                }
            }
        }
        self.overlayView.setContentVisible(!isEmpty)
    }

    private func updatePlaybackState() {
        for cell in self.collectionView.visibleCells {
            guard let feedCell = cell as? SwipeVideoFeedCell, let indexPath = self.collectionView.indexPath(for: feedCell) else {
                continue
            }
            feedCell.setCurrent(indexPath.item == self.currentIndex && self.isAppeared)
        }
        self.scheduleWatchMark()
    }

    private func scheduleWatchMark() {
        self.watchGeneration += 1
        let generation = self.watchGeneration
        guard self.isAppeared, self.currentIndex >= 0, self.currentIndex < self.items.count else {
            return
        }
        let messageId = self.items[self.currentIndex].messageId
        self.loader.markShown(messageId)
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) { [weak self] in
            guard let self, self.watchGeneration == generation, self.isAppeared, self.currentIndex >= 0, self.currentIndex < self.items.count, self.items[self.currentIndex].messageId == messageId else {
                return
            }
            self.loader.markWatched(messageId)
        }
    }

    private func pausePlayback() {
        for cell in self.collectionView.visibleCells {
            if let feedCell = cell as? SwipeVideoFeedCell {
                feedCell.pauseAndDetach()
            }
        }
    }

    private func videoAspectRatio(for item: SwipeVideoItem?) -> CGFloat? {
        guard let item, let dimensions = item.file.dimensions, dimensions.width > 0, dimensions.height > 0 else {
            return nil
        }
        return CGFloat(dimensions.width) / CGFloat(dimensions.height)
    }

    private var isCurrentlyLandscape: Bool {
        if let windowScene = self.view.window?.windowScene {
            return windowScene.interfaceOrientation.isLandscape
        }
        return UIDevice.current.orientation.isLandscape
    }

    private func setSupportedOrientations(_ orientations: UIInterfaceOrientationMask) {
        let supported = ViewControllerSupportedOrientations(regularSize: orientations, compactSize: orientations)
        if self.supportedOrientations != supported {
            self.supportedOrientations = supported
            self.view.window?.layoutIfNeeded()
        }
    }

    private func updateVideoOrientation(for item: SwipeVideoItem?) {
        let aspectRatio = self.videoAspectRatio(for: item)
        let isLandscapeVideo = (aspectRatio ?? 0.0) > 1.0
        self.overlayView.videoAspectRatio = aspectRatio
        let itemChanged = self.orientationMessageId != item?.messageId
        self.orientationMessageId = item?.messageId
        if isLandscapeVideo {
            self.setSupportedOrientations(.allButUpsideDown)
            if itemChanged && self.isCurrentlyLandscape {
                self.context.sharedContext.applicationBindings.forceOrientation(.portrait)
            }
        } else {
            self.setSupportedOrientations(.portrait)
            if self.isCurrentlyLandscape {
                self.context.sharedContext.applicationBindings.forceOrientation(.portrait)
            }
        }
    }

    private func resetOrientationToPortrait() {
        self.setSupportedOrientations(.portrait)
        if self.isCurrentlyLandscape {
            self.context.sharedContext.applicationBindings.forceOrientation(.portrait)
        }
    }

    private func handleToggleFullscreen() {
        guard self.currentIndex >= 0, self.currentIndex < self.items.count else {
            return
        }
        let item = self.items[self.currentIndex]
        guard (self.videoAspectRatio(for: item) ?? 0.0) > 1.0 else {
            return
        }
        if self.isCurrentlyLandscape {
            self.setSupportedOrientations(.portrait)
            self.context.sharedContext.applicationBindings.forceOrientation(.portrait)
        } else {
            self.setSupportedOrientations(.allButUpsideDown)
            self.context.sharedContext.applicationBindings.forceOrientation(.landscapeRight)
        }
    }

    private func updateOverlayForCurrentItem() {
        guard self.currentIndex >= 0, self.currentIndex < self.items.count else {
            self.updateVideoOrientation(for: nil)
            self.overlayView.update(sourceTitle: "", caption: "", isLiked: false, isFavorited: false)
            self.overlayView.updateSaveState(progress: nil, isSaved: false)
            return
        }
        let item = self.items[self.currentIndex]
        self.updateVideoOrientation(for: item)
        let isLiked = self.likeOverrides[item.messageId] ?? self.itemHasHeartReaction(item)
        let isFavorited = self.favoriteStore.isFavorited(messageId: item.messageId)
        self.overlayView.update(sourceTitle: item.sourceTitle, caption: item.caption, isLiked: isLiked, isFavorited: isFavorited)
        self.overlayView.updateSaveState(progress: self.saveProgress[item.messageId], isSaved: self.savedMessageIds.contains(item.messageId))
    }

    private func openSourceManagement() {
        guard self.mode.isSources else {
            return
        }
        let controller = SwipeVideoSourceListController(context: self.context, sourceStore: self.sourceStore, onUpdated: { [weak self] in
            guard let self else {
                return
            }
            self.hasStartedLoading = true
            self.loader.setSources(self.sourceStore.peerIds)
            self.loader.reload()
        })
        if let navigationController = self.navigationController as? NavigationController {
            navigationController.pushViewController(controller)
        } else {
            self.present(controller, in: .window(.root))
        }
    }

    private func itemHasHeartReaction(_ item: SwipeVideoItem) -> Bool {
        let message = item.message
        let isTags = message.areReactionsTags(accountPeerId: self.context.account.peerId)
        let reactions = mergedMessageReactions(attributes: message.attributes, isTags: isTags)?.reactions ?? []
        for reaction in reactions {
            guard reaction.isSelected else {
                continue
            }
            if case let .builtin(value) = reaction.value {
                if value == "\u{2764}" || value == "\u{2764}\u{FE0F}" {
                    return true
                }
            }
        }
        return false
    }

    private func handleLike() {
        guard self.currentIndex >= 0, self.currentIndex < self.items.count else {
            return
        }
        let item = self.items[self.currentIndex]
        let message = item.message
        let currentlyLiked = self.likeOverrides[item.messageId] ?? self.itemHasHeartReaction(item)

        let isTags = message.areReactionsTags(accountPeerId: self.context.account.peerId)
        let currentReactions = mergedMessageReactions(attributes: message.attributes, isTags: isTags)?.reactions ?? []
        var updatedReactions: [MessageReaction.Reaction] = currentReactions.filter(\.isSelected).map(\.value)
        updatedReactions.removeAll(where: { reaction in
            if case let .builtin(value) = reaction {
                return value == "\u{2764}" || value == "\u{2764}\u{FE0F}"
            }
            return false
        })
        if !currentlyLiked {
            updatedReactions.append(.builtin("\u{2764}"))
        }

        let mappedReactions: [UpdateMessageReaction] = updatedReactions.map { reaction in
            switch reaction {
            case let .builtin(value):
                return .builtin(value)
            case let .custom(fileId):
                return .custom(fileId: fileId, file: nil)
            case .stars:
                return .stars
            }
        }
        let _ = updateMessageReactionsInteractively(account: self.context.account, messageIds: [message.id], reactions: mappedReactions, isLarge: false, storeAsRecentlyUsed: false).startStandalone()

        if currentlyLiked {
            self.likedStore.remove(messageId: item.messageId)
        } else {
            self.likedStore.add(item)
        }
        self.likeOverrides[item.messageId] = !currentlyLiked
        self.updateOverlayForCurrentItem()
        HapticFeedback().tap()
    }

    private func handleFavorite() {
        guard self.currentIndex >= 0, self.currentIndex < self.items.count else {
            return
        }
        let item = self.items[self.currentIndex]
        let messageId = item.messageId
        let message = item.message
        let signal = enqueueMessages(account: self.context.account, peerId: self.context.account.peerId, messages: [
            .forward(source: message.id, threadId: nil, grouping: .auto, attributes: [ForwardOptionsMessageAttribute(hideNames: true, hideCaptions: false)], correlationId: nil)
        ])
        let _ = (signal |> deliverOnMainQueue).startStandalone(next: { [weak self] _ in
            guard let self else {
                return
            }
            self.favoriteStore.add(item)
            if self.currentIndex >= 0, self.currentIndex < self.items.count, self.items[self.currentIndex].messageId == messageId {
                self.updateOverlayForCurrentItem()
            }
            HapticFeedback().tap()
            self.showToast("已收藏")
        })
    }

    private func isBroadcastChannelMessage(_ item: SwipeVideoItem) -> Bool {
        guard let peer = item.message.peers[item.message.id.peerId] as? TelegramChannel else {
            return false
        }
        if case .broadcast = peer.info {
            return true
        }
        return false
    }

    private func handleComment() {
        guard self.currentIndex >= 0, self.currentIndex < self.items.count else {
            return
        }
        let item = self.items[self.currentIndex]
        guard self.isBroadcastChannelMessage(item) else {
            self.showToast("该来源暂不支持评论")
            return
        }
        let message = item.message
        let signal = self.context.engine.messages.fetchChannelReplyThreadMessage(messageId: message.id, atMessageId: nil)
        self.actionDisposable.set((signal |> deliverOnMainQueue).startStrict(next: { [weak self] threadMessage in
            guard let self else {
                return
            }
            if threadMessage.isNotAvailable {
                self.showToast("该来源暂不支持评论")
                return
            }
            guard let navigationController = self.navigationController as? NavigationController else {
                self.showToast("该来源暂不支持评论")
                return
            }
            let _ = ChatControllerImpl.openMessageReplies(
                context: self.context,
                navigationController: navigationController,
                present: { [weak self] controller, arguments in
                    self?.present(controller, in: .window(.root), with: arguments)
                },
                messageId: message.id,
                isChannelPost: true,
                atMessage: nil,
                displayModalProgress: true,
                resolvedThread: threadMessage
            ).startStandalone()
        }, error: { [weak self] _ in
            self?.showToast("该来源暂不支持评论")
        }))
    }

    private func handleSave() {
        guard self.currentIndex >= 0, self.currentIndex < self.items.count else {
            return
        }
        let item = self.items[self.currentIndex]
        let messageId = item.messageId
        if self.saveDisposables[messageId] != nil {
            return
        }
        let message = item.message
        let file = item.file
        let signal = SaveToCameraRoll.saveToCameraRoll(
            context: self.context,
            userLocation: .peer(message.id.peerId),
            mediaReference: .message(message: MessageReference(message), media: file)
        )
        self.saveProgress[messageId] = 0.0
        self.updateOverlayForCurrentItem()

        let disposable = (signal |> deliverOnMainQueue).startStandalone(next: { [weak self] progress in
            guard let self else {
                return
            }
            self.saveProgress[messageId] = progress
            if self.currentIndex >= 0, self.currentIndex < self.items.count, self.items[self.currentIndex].messageId == messageId {
                self.updateOverlayForCurrentItem()
            }
        }, completed: { [weak self] in
            guard let self else {
                return
            }
            self.saveDisposables[messageId] = nil
            self.saveProgress[messageId] = nil
            self.savedMessageIds.insert(messageId)
            if self.currentIndex >= 0, self.currentIndex < self.items.count, self.items[self.currentIndex].messageId == messageId {
                self.updateOverlayForCurrentItem()
            }
            HapticFeedback().success()
            self.showToast("已保存到相册")
        })
        self.saveDisposables[messageId] = disposable
    }

    private func showToast(_ text: String) {
        let controller = UndoOverlayController(
            presentationData: self.presentationData,
            content: .info(title: nil, text: text, timeout: 1.5, customUndoText: nil),
            elevatedLayout: true,
            position: .bottom,
            action: { _ in return false }
        )
        self.present(controller, in: .window(.root))
    }

    public func scrollViewDidScroll(_ scrollView: UIScrollView) {
        guard scrollView === self.collectionView, !self.items.isEmpty else {
            return
        }
        guard !self.isUpdatingLayoutForRotation, scrollView.isTracking || scrollView.isDragging || scrollView.isDecelerating else {
            return
        }
        let height = max(1.0, self.collectionView.bounds.height)
        let rawIndex = Int(round((scrollView.contentOffset.y + scrollView.contentInset.top) / height))
        let index = max(0, min(self.items.count - 1, rawIndex))
        if index != self.currentIndex {
            self.currentIndex = index
            self.overlayView.hidePlaybackIndicator()
            self.updatePlaybackState()
            self.updateOverlayForCurrentItem()
        }
        if self.items.count > 3 && index >= self.items.count - 3 && !self.loader.isLoading && self.loader.hasMore {
            self.loader.loadMore()
        }
    }

    public func collectionView(_ collectionView: UICollectionView, numberOfItemsInSection section: Int) -> Int {
        return self.items.count
    }

    public func collectionView(_ collectionView: UICollectionView, cellForItemAt indexPath: IndexPath) -> UICollectionViewCell {
        let cell = collectionView.dequeueReusableCell(withReuseIdentifier: "cell", for: indexPath)
        if let feedCell = cell as? SwipeVideoFeedCell, indexPath.item < self.items.count {
            feedCell.configure(context: self.context, item: self.items[indexPath.item], isCurrent: indexPath.item == self.currentIndex && self.isAppeared)
        }
        return cell
    }

    public func collectionView(_ collectionView: UICollectionView, willDisplay cell: UICollectionViewCell, forItemAt indexPath: IndexPath) {
        guard let feedCell = cell as? SwipeVideoFeedCell else {
            return
        }
        feedCell.setCurrent(indexPath.item == self.currentIndex && self.isAppeared)
    }

    public func collectionView(_ collectionView: UICollectionView, didEndDisplaying cell: UICollectionViewCell, forItemAt indexPath: IndexPath) {
        if let feedCell = cell as? SwipeVideoFeedCell {
            feedCell.pauseAndDetach()
        }
    }

    private func setChromeHidden(_ hidden: Bool) {
        if self.isChromeHidden == hidden {
            return
        }
        self.isChromeHidden = hidden
        self.overlayView.setChromeHidden(hidden)
        self.statusBar.statusBarStyle = hidden ? .Hide : .White
    }

    @objc private func handleSingleTap(_ gesture: UITapGestureRecognizer) {
        if CACurrentMediaTime() - self.lastTripleTapTimestamp < 0.5 {
            return
        }
        self.setChromeHidden(!self.isChromeHidden)
    }

    @objc private func handleDoubleTap(_ gesture: UITapGestureRecognizer) {
        let location = gesture.location(in: self.collectionView)
        guard let indexPath = self.collectionView.indexPathForItem(at: location), let feedCell = self.collectionView.cellForItem(at: indexPath) as? SwipeVideoFeedCell, indexPath.item == self.currentIndex else {
            return
        }
        let isPaused = feedCell.togglePlayPause()
        self.overlayView.showPlaybackIndicator(isPaused: isPaused)
        HapticFeedback().tap()
    }

    @objc private func handleTripleTap(_ gesture: UITapGestureRecognizer) {
        self.lastTripleTapTimestamp = CACurrentMediaTime()
        guard self.currentIndex >= 0, self.currentIndex < self.items.count else {
            return
        }
        let item = self.items[self.currentIndex]
        let isLiked = self.likeOverrides[item.messageId] ?? self.itemHasHeartReaction(item)
        if !isLiked {
            self.handleLike()
        } else {
            HapticFeedback().impact()
        }
        let location = gesture.location(in: self.overlayView)
        self.overlayView.playLikeBurst(at: location)
    }

    public func collectionView(_ collectionView: UICollectionView, layout collectionViewLayout: UICollectionViewLayout, sizeForItemAt indexPath: IndexPath) -> CGSize {
        return collectionView.bounds.size
    }

    public func collectionView(_ collectionView: UICollectionView, layout collectionViewLayout: UICollectionViewLayout, minimumLineSpacingForSectionAt section: Int) -> CGFloat {
        return 0.0
    }

    public func collectionView(_ collectionView: UICollectionView, layout collectionViewLayout: UICollectionViewLayout, minimumInteritemSpacingForSectionAt section: Int) -> CGFloat {
        return 0.0
    }
}
