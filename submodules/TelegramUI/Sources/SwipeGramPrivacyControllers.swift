import Foundation
import UIKit
import AsyncDisplayKit
import Display
import SwiftSignalKit
import AccountContext
import TelegramCore
import TelegramPresentationData

final class SwipeGramHiddenSettingsController: ViewController, UITableViewDataSource, UITableViewDelegate {
    private let context: AccountContext
    private var swipeGram: SwipeGramSettings {
        return SwipeGramSettings.forAccount(self.context.account.id.int64)
    }
    private var presentationData: PresentationData
    private var presentationDataDisposable: Disposable?

    private let tableView = UITableView(frame: .zero, style: .insetGrouped)
    private var lastTopInset: CGFloat = 0.0

    init(context: AccountContext) {
        self.context = context
        self.presentationData = context.sharedContext.currentPresentationData.with { $0 }

        super.init(navigationBarPresentationData: NavigationBarPresentationData(presentationTheme: self.presentationData.theme, presentationStrings: self.presentationData.strings))

        self.statusBar.statusBarStyle = self.presentationData.theme.rootController.statusBarStyle.style
        self.title = "隐藏设置页项目"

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
        self.tableView.reloadData()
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

    private func listTitleFont() -> UIFont {
        return Font.regular(self.presentationData.listsFontSize.baseDisplaySize)
    }

    private func listDetailFont() -> UIFont {
        return Font.regular(max(11.0, self.presentationData.listsFontSize.baseDisplaySize - 4.0))
    }

    func numberOfSections(in tableView: UITableView) -> Int {
        return 1
    }

    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        return SwipeGramHiddenSettingsItem.allCases.count
    }

    func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? {
        return "设置页隐藏项目"
    }

    func tableView(_ tableView: UITableView, titleForFooterInSection section: Int) -> String? {
        return "只隐藏本机的设置页入口，不影响功能与账号数据；关闭开关后入口会重新显示。"
    }

    func tableView(_ tableView: UITableView, willDisplayHeaderView view: UIView, forSection section: Int) {
        if let header = view as? UITableViewHeaderFooterView {
            header.textLabel?.font = Font.medium(max(11.0, self.presentationData.listsFontSize.baseDisplaySize - 4.0))
            header.textLabel?.textColor = self.presentationData.theme.list.sectionHeaderTextColor
        }
    }

    func tableView(_ tableView: UITableView, willDisplayFooterView view: UIView, forSection section: Int) {
        if let footer = view as? UITableViewHeaderFooterView {
            footer.textLabel?.font = self.listDetailFont()
            footer.textLabel?.textColor = self.presentationData.theme.list.itemSecondaryTextColor
        }
    }

    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let theme = self.presentationData.theme
        let cell = tableView.dequeueReusableCell(withIdentifier: "switchCell", for: indexPath)
        let item = SwipeGramHiddenSettingsItem.allCases[indexPath.row]
        cell.selectionStyle = .none
        cell.backgroundColor = theme.list.itemBlocksBackgroundColor
        cell.textLabel?.text = item.title
        cell.textLabel?.font = self.listTitleFont()
        cell.textLabel?.textColor = theme.list.itemPrimaryTextColor
        let toggle = UISwitch()
        toggle.onTintColor = theme.list.itemAccentColor
        toggle.tag = indexPath.row
        toggle.isOn = self.swipeGram.isSettingsItemHidden(item)
        toggle.addTarget(self, action: #selector(self.switchChanged(_:)), for: .valueChanged)
        cell.accessoryView = toggle
        return cell
    }

    @objc private func switchChanged(_ sender: UISwitch) {
        let items = SwipeGramHiddenSettingsItem.allCases
        guard sender.tag >= 0 && sender.tag < items.count else {
            return
        }
        let item = items[sender.tag]
        var hidden = self.swipeGram.hiddenSettingsItems
        if sender.isOn {
            hidden.insert(item)
        } else {
            hidden.remove(item)
        }
        self.swipeGram.hiddenSettingsItems = hidden
        HapticFeedback().tap()
    }
}

final class SwipeGramBlockedUsersController: ViewController, UITableViewDataSource, UITableViewDelegate {
    private let context: AccountContext
    private var swipeGram: SwipeGramSettings {
        return SwipeGramSettings.forAccount(self.context.account.id.int64)
    }
    private var presentationData: PresentationData
    private var presentationDataDisposable: Disposable?

    private let tableView = UITableView(frame: .zero, style: .insetGrouped)
    private var lastTopInset: CGFloat = 0.0
    private var blockedIds: [Int64] = []

    init(context: AccountContext) {
        self.context = context
        self.presentationData = context.sharedContext.currentPresentationData.with { $0 }
        self.blockedIds = SwipeGramSettings(accountId: context.account.id.int64).blockedUserIds

        super.init(navigationBarPresentationData: NavigationBarPresentationData(presentationTheme: self.presentationData.theme, presentationStrings: self.presentationData.strings))

        self.statusBar.statusBarStyle = self.presentationData.theme.rootController.statusBarStyle.style
        self.title = "本地屏蔽用户"

        self.tableView.dataSource = self
        self.tableView.delegate = self
        self.tableView.backgroundColor = self.presentationData.theme.list.blocksBackgroundColor
        self.tableView.alwaysBounceVertical = true
        self.tableView.contentInsetAdjustmentBehavior = .never
        self.tableView.register(UITableViewCell.self, forCellReuseIdentifier: "plainCell")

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
        self.blockedIds = self.swipeGram.blockedUserIds
        self.tableView.reloadData()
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

    private func listTitleFont() -> UIFont {
        return Font.regular(self.presentationData.listsFontSize.baseDisplaySize)
    }

    private func listDetailFont() -> UIFont {
        return Font.regular(max(11.0, self.presentationData.listsFontSize.baseDisplaySize - 4.0))
    }

    func numberOfSections(in tableView: UITableView) -> Int {
        return 1
    }

    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        return self.blockedIds.count + 1
    }

    func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? {
        return "本地屏蔽"
    }

    func tableView(_ tableView: UITableView, titleForFooterInSection section: Int) -> String? {
        return "输入数字 TGID 后，该用户在所有聊天记录、搜索结果和评论中的发言都会在本机隐藏。仅本机生效，不调用 Telegram 拉黑接口，对方不会收到通知；屏蔽列表会随 SwipeGram 备份导出/导入。"
    }

    func tableView(_ tableView: UITableView, willDisplayHeaderView view: UIView, forSection section: Int) {
        if let header = view as? UITableViewHeaderFooterView {
            header.textLabel?.font = Font.medium(max(11.0, self.presentationData.listsFontSize.baseDisplaySize - 4.0))
            header.textLabel?.textColor = self.presentationData.theme.list.sectionHeaderTextColor
        }
    }

    func tableView(_ tableView: UITableView, willDisplayFooterView view: UIView, forSection section: Int) {
        if let footer = view as? UITableViewHeaderFooterView {
            footer.textLabel?.font = self.listDetailFont()
            footer.textLabel?.textColor = self.presentationData.theme.list.itemSecondaryTextColor
        }
    }

    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let theme = self.presentationData.theme
        let cell: UITableViewCell
        if let dequeued = tableView.dequeueReusableCell(withIdentifier: "blockedCell") {
            cell = dequeued
        } else {
            cell = UITableViewCell(style: .subtitle, reuseIdentifier: "blockedCell")
        }
        cell.backgroundColor = theme.list.itemBlocksBackgroundColor
        cell.textLabel?.textColor = theme.list.itemPrimaryTextColor
        cell.detailTextLabel?.textColor = theme.list.itemSecondaryTextColor
        cell.detailTextLabel?.font = self.listDetailFont()
        cell.imageView?.image = nil
        cell.imageView?.tintColor = theme.list.itemAccentColor
        cell.accessoryType = .none
        cell.selectionStyle = .default

        if indexPath.row < self.blockedIds.count {
            let id = self.blockedIds[indexPath.row]
            cell.textLabel?.text = "TGID \(id)"
            cell.textLabel?.font = self.listTitleFont()
            cell.detailTextLabel?.text = "已在本机隐藏其所有发言"
            let configuration = UIImage.SymbolConfiguration(pointSize: 21.0, weight: .medium)
            cell.imageView?.image = UIImage(systemName: "person.crop.circle.badge.xmark", withConfiguration: configuration)?.withTintColor(theme.list.itemAccentColor, renderingMode: .alwaysOriginal)
        } else {
            cell.textLabel?.text = "添加屏蔽 TGID"
            cell.textLabel?.font = self.listTitleFont()
            cell.detailTextLabel?.text = "输入对方的数字 Telegram ID"
            let configuration = UIImage.SymbolConfiguration(pointSize: 21.0, weight: .medium)
            cell.imageView?.image = UIImage(systemName: "plus.circle.fill", withConfiguration: configuration)?.withTintColor(theme.list.itemAccentColor, renderingMode: .alwaysOriginal)
        }
        return cell
    }

    func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        if indexPath.row == self.blockedIds.count {
            self.showAddAlert()
        }
    }

    func tableView(_ tableView: UITableView, trailingSwipeActionsConfigurationForRowAt indexPath: IndexPath) -> UISwipeActionsConfiguration? {
        guard indexPath.row < self.blockedIds.count else {
            return nil
        }
        let id = self.blockedIds[indexPath.row]
        let action = UIContextualAction(style: .destructive, title: "移除", handler: { [weak self] _, _, completion in
            guard let self else {
                completion(false)
                return
            }
            self.swipeGram.setUserBlocked(id, blocked: false)
            self.blockedIds = self.swipeGram.blockedUserIds
            self.tableView.reloadData()
            completion(true)
        })
        action.backgroundColor = .systemRed
        return UISwipeActionsConfiguration(actions: [action])
    }

    private func showAddAlert() {
        let alert = UIAlertController(title: "屏蔽 TGID", message: "输入对方的数字 Telegram ID，仅在本机隐藏其所有发言。", preferredStyle: .alert)
        alert.addTextField(configurationHandler: { textField in
            textField.placeholder = "例如 123456789"
            textField.keyboardType = .numberPad
        })
        alert.addAction(UIAlertAction(title: "取消", style: .cancel, handler: nil))
        alert.addAction(UIAlertAction(title: "屏蔽", style: .default, handler: { [weak self, weak alert] _ in
            guard let self, let text = alert?.textFields?.first?.text?.trimmingCharacters(in: .whitespacesAndNewlines), let id = Int64(text), id != 0 else {
                self?.showAlert(title: "TGID 无效", message: "请输入纯数字的 Telegram 用户 ID。")
                return
            }
            self.swipeGram.setUserBlocked(id, blocked: true)
            self.blockedIds = self.swipeGram.blockedUserIds
            self.tableView.reloadData()
        }))
        self.context.sharedContext.applicationBindings.presentNativeController(alert)
    }

    private func showAlert(title: String, message: String) {
        let alert = UIAlertController(title: title, message: message, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "好", style: .default, handler: nil))
        self.context.sharedContext.applicationBindings.presentNativeController(alert)
    }
}
