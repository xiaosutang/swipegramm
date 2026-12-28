import Foundation
import UIKit
import AsyncDisplayKit
import Display
import SwiftSignalKit
import AccountContext
import TelegramPresentationData
import UniformTypeIdentifiers

final class SwipeGramSpaceController: ViewController, UITableViewDataSource, UITableViewDelegate, UIDocumentPickerDelegate {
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
        return 4
    }

    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        switch section {
        case 0:
            return 3
        case 1:
            return 2
        case 2:
            return 3
        default:
            return 2
        }
    }

    func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? {
        switch section {
        case 0:
            return "功能"
        case 1:
            return "手势与浏览"
        case 2:
            return "底部导航栏"
        default:
            return "数据备份"
        }
    }

    func tableView(_ tableView: UITableView, titleForFooterInSection section: Int) -> String? {
        switch section {
        case 1:
            return "开启“三击消息转发”后，在聊天里对消息三击会直接打开转发，双击点赞反应会略慢。画廊上下滑只影响从聊天点开的图片/视频预览，关闭仍用左上角返回。"
        case 2:
            return "“聊天”和“设置”始终显示。关闭其他标签后，底栏只保留这两项。"
        case 3:
            return "导出的 JSON 包含点赞、收藏、已看记录、来源与 SwipeGram 设置。导入时合并：点赞和收藏按消息去重，来源取并集，设置覆盖。"
        default:
            return nil
        }
    }

    private func configureFeatureCell(_ cell: UITableViewCell, theme: PresentationTheme) {
        cell.accessoryType = .disclosureIndicator
        cell.selectionStyle = .default
        cell.backgroundColor = theme.list.itemBlocksBackgroundColor
        cell.textLabel?.textColor = theme.list.itemPrimaryTextColor
        cell.detailTextLabel?.textColor = theme.list.itemSecondaryTextColor
    }

    private func configureSwitchCell(_ cell: UITableViewCell, title: String, isOn: Bool, tag: Int, theme: PresentationTheme) {
        cell.selectionStyle = .none
        cell.backgroundColor = theme.list.itemBlocksBackgroundColor
        cell.textLabel?.textColor = theme.list.itemPrimaryTextColor
        let toggle = UISwitch()
        toggle.onTintColor = theme.list.itemAccentColor
        toggle.tag = tag
        toggle.isOn = isOn
        toggle.addTarget(self, action: #selector(self.switchChanged(_:)), for: .valueChanged)
        cell.accessoryView = toggle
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
            self.configureFeatureCell(cell, theme: theme)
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

        if indexPath.section == 1 {
            if indexPath.row == 0 {
                let cell = tableView.dequeueReusableCell(withIdentifier: "switchCell", for: indexPath)
                self.configureSwitchCell(cell, title: "三击消息转发", isOn: SwipeGramSettings.isTripleTapForwardEnabled, tag: 10, theme: theme)
                return cell
            }
            let cell: UITableViewCell
            if let dequeued = tableView.dequeueReusableCell(withIdentifier: "featureCell") {
                cell = dequeued
            } else {
                cell = UITableViewCell(style: .subtitle, reuseIdentifier: "featureCell")
            }
            self.configureFeatureCell(cell, theme: theme)
            cell.textLabel?.text = "画廊上下滑"
            cell.detailTextLabel?.text = SwipeGramSettings.galleryPagingMode.title
            cell.imageView?.image = self.iconImage("arrow.up.arrow.down", color: theme.list.itemAccentColor)
            cell.imageView?.tintColor = theme.list.itemAccentColor
            return cell
        }

        if indexPath.section == 2 {
            let cell = tableView.dequeueReusableCell(withIdentifier: "switchCell", for: indexPath)
            switch indexPath.row {
            case 0:
                self.configureSwitchCell(cell, title: "显示“通话”标签", isOn: self.tabSettings.showCallsTab, tag: 0, theme: theme)
            case 1:
                self.configureSwitchCell(cell, title: "显示“动态”标签", isOn: self.tabSettings.showNewsTab, tag: 1, theme: theme)
            default:
                self.configureSwitchCell(cell, title: "显示“联系人”标签", isOn: self.tabSettings.showContactsTab, tag: 2, theme: theme)
            }
            return cell
        }

        let cell: UITableViewCell
        if let dequeued = tableView.dequeueReusableCell(withIdentifier: "featureCell") {
            cell = dequeued
        } else {
            cell = UITableViewCell(style: .subtitle, reuseIdentifier: "featureCell")
        }
        self.configureFeatureCell(cell, theme: theme)
        if indexPath.row == 0 {
            cell.textLabel?.text = "导出数据"
            cell.detailTextLabel?.text = "生成 JSON 备份文件并分享"
            cell.imageView?.image = self.iconImage("square.and.arrow.up", color: theme.list.itemAccentColor)
        } else {
            cell.textLabel?.text = "导入数据"
            cell.detailTextLabel?.text = "从 JSON 备份合并导入"
            cell.imageView?.image = self.iconImage("square.and.arrow.down", color: theme.list.itemAccentColor)
        }
        cell.imageView?.tintColor = theme.list.itemAccentColor
        return cell
    }

    func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        if indexPath.section == 0 {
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
            return
        }
        if indexPath.section == 1 && indexPath.row == 1 {
            self.showGalleryPagingModePicker(indexPath: indexPath)
            return
        }
        if indexPath.section == 3 {
            if indexPath.row == 0 {
                self.handleExport()
            } else {
                self.handleImport()
            }
        }
    }

    private func showGalleryPagingModePicker(indexPath: IndexPath) {
        let alert = UIAlertController(title: "画廊上下滑", message: nil, preferredStyle: .actionSheet)
        for mode in SwipeGramGalleryPagingMode.allCases {
            alert.addAction(UIAlertAction(title: mode.title, style: .default, handler: { [weak self] _ in
                SwipeGramSettings.galleryPagingMode = mode
                self?.tableView.reloadData()
            }))
        }
        alert.addAction(UIAlertAction(title: "取消", style: .cancel, handler: nil))
        if let popover = alert.popoverPresentationController {
            popover.sourceView = self.tableView
            if let cell = self.tableView.cellForRow(at: indexPath) {
                popover.sourceRect = cell.bounds
            }
            popover.permittedArrowDirections = [.up, .down]
        }
        self.context.sharedContext.applicationBindings.presentNativeController(alert)
    }

    @objc private func switchChanged(_ sender: UISwitch) {
        switch sender.tag {
        case 0:
            self.tabSettings.showCallsTab = sender.isOn
        case 1:
            self.tabSettings.showNewsTab = sender.isOn
        case 2:
            self.tabSettings.showContactsTab = sender.isOn
        default:
            SwipeGramSettings.isTripleTapForwardEnabled = sender.isOn
        }
        HapticFeedback().tap()
    }

    private func handleExport() {
        let backup = SwipeGramBackup.makeBackup(context: self.context)
        guard let data = SwipeGramBackup.encode(backup) else {
            self.showAlert(title: "导出失败", message: "无法生成备份文件。")
            return
        }
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyyMMdd-HHmmss"
        let fileName = "swipegram-backup-\(formatter.string(from: Date())).json"
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(fileName)
        do {
            try data.write(to: url, options: .atomic)
        } catch {
            self.showAlert(title: "导出失败", message: "无法写入备份文件。")
            return
        }
        let activity = UIActivityViewController(activityItems: [url], applicationActivities: nil)
        if let popover = activity.popoverPresentationController {
            popover.sourceView = self.tableView
            popover.sourceRect = CGRect(x: self.tableView.bounds.midX, y: self.tableView.bounds.midY, width: 1.0, height: 1.0)
            popover.permittedArrowDirections = []
        }
        self.context.sharedContext.applicationBindings.presentNativeController(activity)
    }

    private func handleImport() {
        let picker = UIDocumentPickerViewController(forOpeningContentTypes: [.json], asCopy: true)
        picker.delegate = self
        picker.allowsMultipleSelection = false
        self.context.sharedContext.applicationBindings.presentNativeController(picker)
    }

    func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
        guard let url = urls.first else {
            return
        }
        controller.dismiss(animated: true, completion: { [weak self] in
            self?.importBackup(from: url)
        })
    }

    private func importBackup(from url: URL) {
        let didAccess = url.startAccessingSecurityScopedResource()
        defer {
            if didAccess {
                url.stopAccessingSecurityScopedResource()
            }
        }
        guard let data = try? Data(contentsOf: url), let backup = SwipeGramBackup.decode(data) else {
            self.showAlert(title: "导入失败", message: "无法读取备份文件，或备份版本不受支持。")
            return
        }
        let result = SwipeGramBackup.merge(backup: backup, context: self.context)
        self.sourceStore = SwipeVideoSourceStore()
        self.likedStore = SwipeLikedVideoStore(context: self.context)
        self.tableView.reloadData()
        self.showAlert(title: "导入成功", message: "已合并 \(result.accountCount) 个账号的数据：\(result.mergedLikedCount) 条点赞、\(result.mergedFavoriteCount) 条收藏，以及来源与设置。")
    }

    private func showAlert(title: String, message: String) {
        let alert = UIAlertController(title: title, message: message, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "好", style: .default, handler: nil))
        self.context.sharedContext.applicationBindings.presentNativeController(alert)
    }

    private func pushScreen(_ controller: ViewController) {
        if let navigationController = self.navigationController as? NavigationController {
            navigationController.pushViewController(controller)
        } else {
            self.present(controller, in: .window(.root))
        }
    }
}
