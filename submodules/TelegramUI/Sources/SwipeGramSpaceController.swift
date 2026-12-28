import Foundation
import UIKit
import AsyncDisplayKit
import Display
import SwiftSignalKit
import AccountContext
import TelegramPresentationData

final class SwipeGramSpaceController: ViewController, UITableViewDataSource, UITableViewDelegate {
    private let context: AccountContext
    private var sourceStore: SwipeVideoSourceStore
    private var likedStore: SwipeLikedVideoStore
    private let tabSettings = SwipeGramTabSettings()

    private var presentationData: PresentationData
    private var presentationDataDisposable: Disposable?

    private let tableView = UITableView(frame: .zero, style: .insetGrouped)

    init(context: AccountContext) {
        self.context = context
        self.sourceStore = SwipeVideoSourceStore()
        self.likedStore = SwipeLikedVideoStore(context: context)
        self.presentationData = context.sharedContext.currentPresentationData.with { $0 }

        super.init(navigationBarPresentationData: NavigationBarPresentationData(presentationTheme: self.presentationData.theme, presentationStrings: self.presentationData.strings))

        self.statusBar.statusBarStyle = self.presentationData.theme.rootController.statusBarStyle.style
        self.title = "SwipeGram"

        self.tableView.dataSource = self
        self.tableView.delegate = self
        self.tableView.backgroundColor = self.presentationData.theme.list.blocksBackgroundColor
        self.tableView.alwaysBounceVertical = true
        self.tableView.contentInsetAdjustmentBehavior = .never
        self.tableView.register(UITableViewCell.self, forCellReuseIdentifier: "switchCell")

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
    }

    required init(coder aDecoder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    deinit {
        self.presentationDataDisposable?.dispose()
    }

    override func loadDisplayNode() {
        let node = ASDisplayNode()
        node.backgroundColor = self.presentationData.theme.list.blocksBackgroundColor
        self.displayNode = node
        self.displayNode.view.addSubview(self.tableView)
        self.displayNodeDidLoad()
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)

        self.sourceStore = SwipeVideoSourceStore()
        self.likedStore = SwipeLikedVideoStore(context: self.context)
        self.tableView.reloadData()
    }

    override func containerLayoutUpdated(_ layout: ContainerViewLayout, transition: ContainedViewLayoutTransition) {
        super.containerLayoutUpdated(layout, transition: transition)

        let bounds = CGRect(origin: CGPoint(), size: layout.size)
        transition.updateFrame(node: self.displayNode, frame: bounds)

        let navigationBarHeight = self.navigationLayout(layout: layout).navigationFrame.maxY
        self.tableView.frame = bounds
        let insets = UIEdgeInsets(top: navigationBarHeight, left: 0.0, bottom: layout.safeInsets.bottom, right: 0.0)
        self.tableView.contentInset = insets
        self.tableView.scrollIndicatorInsets = insets
    }

    private func applyPresentationData() {
        if self.isNodeLoaded {
            self.displayNode.backgroundColor = self.presentationData.theme.list.blocksBackgroundColor
        }
        self.tableView.backgroundColor = self.presentationData.theme.list.blocksBackgroundColor
        self.tableView.reloadData()
    }

    private func iconImage(_ name: String, color: UIColor) -> UIImage? {
        let configuration = UIImage.SymbolConfiguration(pointSize: 21.0, weight: .medium)
        return UIImage(systemName: name, withConfiguration: configuration)?.withTintColor(color, renderingMode: .alwaysOriginal)
    }

    func numberOfSections(in tableView: UITableView) -> Int {
        return 2
    }

    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        return 3
    }

    func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? {
        if section == 0 {
            return "功能"
        }
        return "底部导航栏"
    }

    func tableView(_ tableView: UITableView, titleForFooterInSection section: Int) -> String? {
        if section == 1 {
            return "“聊天”和“设置”始终显示。关闭其他标签后，底栏只保留这两项。"
        }
        return nil
    }

    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let theme = self.presentationData.theme
        if indexPath.section == 0 {
            let cell: UITableViewCell
            if let dequeued = tableView.dequeueReusableCell(withIdentifier: "featureCell") {
                cell = dequeued
            } else {
                cell = UITableViewCell(style: .subtitle, reuseIdentifier: "featureCell")
            }
            cell.accessoryType = .disclosureIndicator
            cell.selectionStyle = .default
            cell.backgroundColor = theme.list.itemBlocksBackgroundColor
            cell.textLabel?.textColor = theme.list.itemPrimaryTextColor
            cell.detailTextLabel?.textColor = theme.list.itemSecondaryTextColor
            switch indexPath.row {
            case 0:
                cell.textLabel?.text = "刷视频"
                if self.sourceStore.peerIds.isEmpty {
                    cell.detailTextLabel?.text = "添加来源后开始刷视频"
                } else {
                    cell.detailTextLabel?.text = "已选 \(self.sourceStore.peerIds.count) 个来源"
                }
                cell.imageView?.image = self.iconImage("play.rectangle.fill", color: theme.list.itemAccentColor)
                cell.imageView?.tintColor = theme.list.itemAccentColor
            case 1:
                cell.textLabel?.text = "点赞的视频"
                let groups = self.likedStore.monthGroups()
                if self.likedStore.items.isEmpty {
                    cell.detailTextLabel?.text = "还没有点赞的视频"
                } else {
                    cell.detailTextLabel?.text = "\(self.likedStore.items.count) 个视频 · \(groups.count) 个月份"
                }
                cell.imageView?.image = self.iconImage("heart.fill", color: .systemRed)
                cell.imageView?.tintColor = .systemRed
            default:
                cell.textLabel?.text = "视频来源管理"
                cell.detailTextLabel?.text = "\(self.sourceStore.peerIds.count) 个来源"
                cell.imageView?.image = self.iconImage("slider.horizontal.3", color: theme.list.itemAccentColor)
                cell.imageView?.tintColor = theme.list.itemAccentColor
            }
            return cell
        }

        let cell = tableView.dequeueReusableCell(withIdentifier: "switchCell", for: indexPath)
        cell.selectionStyle = .none
        cell.backgroundColor = theme.list.itemBlocksBackgroundColor
        cell.textLabel?.textColor = theme.list.itemPrimaryTextColor
        let toggle = UISwitch()
        toggle.onTintColor = theme.list.itemAccentColor
        toggle.tag = indexPath.row
        switch indexPath.row {
        case 0:
            cell.textLabel?.text = "显示“通话”标签"
            toggle.isOn = self.tabSettings.showCallsTab
        case 1:
            cell.textLabel?.text = "显示“动态”标签"
            toggle.isOn = self.tabSettings.showNewsTab
        default:
            cell.textLabel?.text = "显示“联系人”标签"
            toggle.isOn = self.tabSettings.showContactsTab
        }
        toggle.addTarget(self, action: #selector(self.switchChanged(_:)), for: .valueChanged)
        cell.accessoryView = toggle
        return cell
    }

    func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        guard indexPath.section == 0 else {
            return
        }
        switch indexPath.row {
        case 0:
            self.pushScreen(SwipeVideoFeedController(context: self.context))
        case 1:
            self.pushScreen(SwipeLikedVideosController(context: self.context))
        default:
            let controller = SwipeVideoSourceListController(context: self.context, sourceStore: self.sourceStore, onUpdated: { [weak self] in
                self?.tableView.reloadData()
            })
            self.pushScreen(controller)
        }
    }

    @objc private func switchChanged(_ sender: UISwitch) {
        switch sender.tag {
        case 0:
            self.tabSettings.showCallsTab = sender.isOn
        case 1:
            self.tabSettings.showNewsTab = sender.isOn
        default:
            self.tabSettings.showContactsTab = sender.isOn
        }
        HapticFeedback().tap()
    }

    private func pushScreen(_ controller: ViewController) {
        if let navigationController = self.navigationController as? NavigationController {
            navigationController.pushViewController(controller)
        } else {
            self.present(controller, in: .window(.root))
        }
    }
}
