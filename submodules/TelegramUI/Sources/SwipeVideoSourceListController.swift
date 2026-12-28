import Foundation
import UIKit
import AsyncDisplayKit
import Display
import SwiftSignalKit
import Postbox
import TelegramCore
import AccountContext
import TelegramPresentationData
import LocalizedPeerData

final class SwipeVideoSourceListController: ViewController, UITableViewDataSource, UITableViewDelegate {
    private let context: AccountContext
    private let sourceStore: SwipeVideoSourceStore
    private let onUpdated: () -> Void

    private var presentationData: PresentationData
    private var presentationDataDisposable: Disposable?

    private var peerIds: [EnginePeer.Id]
    private var peers: [EnginePeer.Id: EnginePeer] = [:]

    private let tableView = UITableView(frame: .zero, style: .insetGrouped)
    private var lastTopInset: CGFloat = 0.0
    private var loadDisposable: Disposable?

    init(context: AccountContext, sourceStore: SwipeVideoSourceStore, onUpdated: @escaping () -> Void) {
        self.context = context
        self.sourceStore = sourceStore
        self.onUpdated = onUpdated
        self.presentationData = context.sharedContext.currentPresentationData.with { $0 }
        self.peerIds = sourceStore.peerIds

        super.init(navigationBarPresentationData: NavigationBarPresentationData(presentationTheme: self.presentationData.theme, presentationStrings: self.presentationData.strings))

        self.statusBar.statusBarStyle = self.presentationData.theme.rootController.statusBarStyle.style
        self.title = "视频来源"
        self.navigationItem.rightBarButtonItem = UIBarButtonItem(title: "添加来源", style: .plain, target: self, action: #selector(self.addPressed))

        self.tableView.dataSource = self
        self.tableView.delegate = self
        self.tableView.backgroundColor = self.presentationData.theme.list.blocksBackgroundColor
        self.tableView.alwaysBounceVertical = true
        self.tableView.contentInsetAdjustmentBehavior = .never

        self.presentationDataDisposable = (context.sharedContext.presentationData
        |> deliverOnMainQueue).startStrict(next: { [weak self] presentationData in
            guard let self else {
                return
            }
            if presentationData.theme !== self.presentationData.theme {
                self.presentationData = presentationData
                self.statusBar.statusBarStyle = presentationData.theme.rootController.statusBarStyle.style
                self.navigationBar?.updatePresentationData(NavigationBarPresentationData(presentationTheme: presentationData.theme, presentationStrings: presentationData.strings), transition: .immediate)
                self.applyPresentationData()
            }
        })

        self.reloadPeers()
    }

    required init(coder aDecoder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    deinit {
        self.presentationDataDisposable?.dispose()
        self.loadDisposable?.dispose()
    }

    override func loadDisplayNode() {
        let node = ASDisplayNode()
        node.backgroundColor = self.presentationData.theme.list.blocksBackgroundColor
        self.displayNode = node
        self.displayNode.view.addSubview(self.tableView)
        self.displayNodeDidLoad()
    }

    override func containerLayoutUpdated(_ layout: ContainerViewLayout, transition: ContainedViewLayoutTransition) {
        super.containerLayoutUpdated(layout, transition: transition)

        let bounds = CGRect(origin: CGPoint(), size: layout.size)
        transition.updateFrame(node: self.displayNode, frame: bounds)

        let navigationBarHeight = self.navigationLayout(layout: layout).navigationFrame.maxY
        let wasAtTop = abs(self.tableView.contentOffset.y + self.lastTopInset) < 1.0
        self.lastTopInset = navigationBarHeight
        self.tableView.frame = bounds
        let insets = UIEdgeInsets(top: navigationBarHeight, left: 0.0, bottom: layout.safeInsets.bottom, right: 0.0)
        self.tableView.contentInset = insets
        self.tableView.scrollIndicatorInsets = insets
        if wasAtTop {
            self.tableView.contentOffset = CGPoint(x: 0.0, y: -navigationBarHeight)
        }
    }

    private func applyPresentationData() {
        if self.isNodeLoaded {
            self.displayNode.backgroundColor = self.presentationData.theme.list.blocksBackgroundColor
        }
        self.tableView.backgroundColor = self.presentationData.theme.list.blocksBackgroundColor
        self.tableView.reloadData()
    }

    private func reloadPeers() {
        self.peerIds = self.sourceStore.peerIds
        self.loadDisposable?.dispose()
        self.loadDisposable = nil

        let peerIds = self.peerIds
        if peerIds.isEmpty {
            self.peers = [:]
            self.tableView.reloadData()
            return
        }

        let signal = self.context.engine.data.get(
            EngineDataMap(peerIds.map { TelegramEngine.EngineData.Item.Peer.Peer(id: $0) })
        )
        self.loadDisposable = (signal |> deliverOnMainQueue).startStrict(next: { [weak self] peers in
            guard let self else {
                return
            }
            var result: [EnginePeer.Id: EnginePeer] = [:]
            for (peerId, maybePeer) in peers {
                if let peer = maybePeer {
                    result[peerId] = peer
                }
            }
            self.peers = result
            self.peerIds = self.sourceStore.peerIds
            self.tableView.reloadData()
        })
    }

    private func peerTypeText(_ peer: EnginePeer) -> String {
        switch peer {
        case let .user(user):
            if user.botInfo != nil {
                return "Bot"
            }
            return "私聊"
        case .legacyGroup:
            return "群组"
        case let .channel(channel):
            if case .broadcast = channel.info {
                return "频道"
            }
            return "群组"
        case .community:
            return "社区"
        case .secretChat:
            return "私密对话"
        }
    }

    @objc private func addPressed() {
        let controller = self.context.sharedContext.makePeerSelectionController(PeerSelectionControllerParams(
            context: self.context,
            filter: [.excludeDisabled, .excludeSecretChats, .doNotSearchMessages],
            hasFilters: false,
            hasChatListSelector: true,
            hasContactSelector: true,
            hasGlobalSearch: true,
            title: "添加视频来源",
            multipleSelection: true,
            immediatelyActivateMultipleSelection: true
        ))
        controller.multiplePeersSelected = { [weak self, weak controller] peers, _, _, _, _, _ in
            guard let self else {
                controller?.dismiss()
                return
            }
            self.sourceStore.add(peers.map { $0.id })
            self.reloadPeers()
            self.onUpdated()
            controller?.dismiss()
        }
        controller.peerSelected = { [weak self, weak controller] peer, _ in
            guard let self else {
                controller?.dismiss()
                return
            }
            self.sourceStore.add([peer.id])
            self.reloadPeers()
            self.onUpdated()
            controller?.dismiss()
        }
        if let navigationController = self.navigationController as? NavigationController {
            navigationController.pushViewController(controller)
        } else {
            self.present(controller, in: .window(.root))
        }
    }

    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        return self.peerIds.count
    }

    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let reuseIdentifier = "swipeSourceCell"
        let cell: UITableViewCell
        if let dequeued = tableView.dequeueReusableCell(withIdentifier: reuseIdentifier) {
            cell = dequeued
        } else {
            cell = UITableViewCell(style: .subtitle, reuseIdentifier: reuseIdentifier)
        }

        if indexPath.row < self.peerIds.count {
            let peerId = self.peerIds[indexPath.row]
            if let peer = self.peers[peerId] {
                cell.textLabel?.text = peer.displayTitle(strings: self.presentationData.strings, displayOrder: self.presentationData.nameDisplayOrder)
                cell.detailTextLabel?.text = self.peerTypeText(peer)
            } else {
                cell.textLabel?.text = "..."
                cell.detailTextLabel?.text = nil
            }
        } else {
            cell.textLabel?.text = nil
            cell.detailTextLabel?.text = nil
        }
        cell.textLabel?.textColor = self.presentationData.theme.list.itemPrimaryTextColor
        cell.detailTextLabel?.textColor = self.presentationData.theme.list.itemSecondaryTextColor
        cell.backgroundColor = self.presentationData.theme.list.itemBlocksBackgroundColor
        cell.selectionStyle = .none
        return cell
    }

    func tableView(_ tableView: UITableView, trailingSwipeActionsConfigurationForRowAt indexPath: IndexPath) -> UISwipeActionsConfiguration? {
        let action = UIContextualAction(style: .destructive, title: "删除", handler: { [weak self] _, _, completion in
            guard let self else {
                completion(false)
                return
            }
            guard indexPath.row < self.peerIds.count else {
                completion(false)
                return
            }
            let peerId = self.peerIds[indexPath.row]
            self.sourceStore.remove(peerId)
            self.peerIds = self.sourceStore.peerIds
            self.peers.removeValue(forKey: peerId)
            tableView.deleteRows(at: [indexPath], with: .automatic)
            completion(true)
            self.onUpdated()
        })
        action.backgroundColor = .systemRed
        return UISwipeActionsConfiguration(actions: [action])
    }
}
