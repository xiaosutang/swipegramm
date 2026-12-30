import Foundation
import UIKit
import AsyncDisplayKit
import Display
import SwiftSignalKit
import AccountContext
import TelegramCore
import TelegramPresentationData
import TelegramUIPreferences
import AccountUtils
import SettingsUI
import PremiumUI
import UniformTypeIdentifiers

private let swipeGramFontSizes: [PresentationFontSize] = [.extraSmall, .small, .medium, .regular, .large, .extraLarge, .extraLargeX2]

private func swipeGramFontSizeIndex(_ fontSize: PresentationFontSize) -> Int {
    switch fontSize {
    case .extraSmall:
        return 0
    case .small:
        return 1
    case .medium:
        return 2
    case .regular:
        return 3
    case .large:
        return 4
    case .extraLarge:
        return 5
    case .extraLargeX2:
        return 6
    }
}

final class SwipeGramSpaceController: ViewController, UITableViewDataSource, UITableViewDelegate, UIDocumentPickerDelegate {
    private let context: AccountContext
    private var sourceStore: SwipeVideoSourceStore
    private var likedStore: SwipeLikedVideoStore
    private let swipeGram: SwipeGramSettings
    private let tabSettings: SwipeGramTabSettings

    private var presentationData: PresentationData
    private var presentationDataDisposable: Disposable?
    private var accountsAndPeersDisposable: Disposable?
    private var accountsAndPeers: ((AccountContext, EnginePeer)?, [(AccountContext, EnginePeer, Int32)])?
    private let logoutConfirmationDisposable = MetaDisposable()

    private let tableView = UITableView(frame: .zero, style: .insetGrouped)
    private var lastTopInset: CGFloat = 0.0
    private var isAdjustingFontSize: Bool = false

    init(context: AccountContext) {
        self.context = context
        self.swipeGram = SwipeGramSettings(accountId: context.account.id.int64)
        self.tabSettings = SwipeGramTabSettings(accountId: context.account.id.int64)
        self.sourceStore = SwipeVideoSourceStore(accountId: context.account.id.int64)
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

        self.accountsAndPeersDisposable = (activeAccountsAndPeers(context: context)
        |> deliverOnMainQueue).startStrict(next: { [weak self] value in
            guard let self else {
                return
            }
            self.accountsAndPeers = value
            self.tableView.reloadData()
        })

        self.presentationDataDisposable = (context.sharedContext.presentationData
        |> deliverOnMainQueue).startStrict(next: { [weak self] presentationData in
            guard let self else {
                return
            }
            let themeChanged = presentationData.theme !== self.presentationData.theme
            let fontSizeChanged = presentationData.chatFontSize != self.presentationData.chatFontSize || presentationData.listsFontSize != self.presentationData.listsFontSize
            if themeChanged {
                self.presentationData = presentationData
                self.statusBar.statusBarStyle = presentationData.theme.rootController.statusBarStyle.style
                self.navigationBar?.updatePresentationData(NavigationBarPresentationData(presentationTheme: presentationData.theme, presentationStrings: presentationData.strings), transition: .immediate)
                self.applyPresentationData()
            } else if fontSizeChanged {
                self.presentationData = presentationData
                if self.isAdjustingFontSize {
                    self.updateFontSizeCell()
                } else {
                    self.tableView.reloadData()
                }
            }
        })
    }

    required init(coder aDecoder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    deinit {
        self.presentationDataDisposable?.dispose()
        self.accountsAndPeersDisposable?.dispose()
        self.logoutConfirmationDisposable.dispose()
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

        self.sourceStore = SwipeVideoSourceStore(accountId: self.context.account.id.int64)
        self.likedStore = SwipeLikedVideoStore(context: self.context)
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

    private func iconImage(_ name: String, color: UIColor) -> UIImage? {
        let configuration = UIImage.SymbolConfiguration(pointSize: 21.0, weight: .medium)
        return UIImage(systemName: name, withConfiguration: configuration)?.withTintColor(color, renderingMode: .alwaysOriginal)
    }

    func numberOfSections(in tableView: UITableView) -> Int {
        return 7
    }

    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        switch section {
        case 0:
            return (self.accountsAndPeers?.1 ?? []).count + 2
        case 1:
            return 3
        case 2:
            return 4
        case 3:
            return 2
        case 4:
            return 3
        case 5:
            return 7
        default:
            return 2
        }
    }

    func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? {
        switch section {
        case 0:
            return "账号"
        case 1:
            return "功能"
        case 2:
            return "手势与浏览"
        case 3:
            return "字体与外观"
        case 4:
            return "底部导航栏"
        case 5:
            return "隐私与资料"
        default:
            return "数据备份"
        }
    }

    func tableView(_ tableView: UITableView, titleForFooterInSection section: Int) -> String? {
        switch section {
        case 0:
            return "点击其他账号即可直接切换；添加账号沿用 Telegram 多账号上限；退出当前账号会走原生确认流程。"
        case 1:
            return nil
        case 2:
            return "开启“三击消息转发”后，在聊天里对消息三击会直接打开转发，双击点赞反应会略慢。关闭语音按钮后输入框会自动向右延展，避免误触录音。画廊上下滑只影响从聊天点开的图片/视频预览，关闭仍用左上角返回。"
        case 3:
            return "字体大小共 7 档，同时调整聊天与列表字号。自定义字体支持 .ttf / .otf / .ttc，导入后全局生效；部分系统控件或已打开的聊天可能需重新进入或重启 App 后完全生效。字体文件不会写入备份。"
        case 4:
            return "“聊天”和“设置”始终显示。关闭其他标签后，底栏只保留这两项。"
        case 5:
            return "隐藏赞助广告只在本机过滤 bot 顶部广告、频道动态广告和动态页广告；资料显示只影响本机资料页，注册日期优先使用 Telegram 返回的月份，没有时按 TGID 估算并标注“约”；隐藏设置页手机号会把设置页头部、复制菜单和编辑页的手机号替换为隐藏。本地屏蔽列表支持输入 TGID，聊天记录、搜索、评论、聊天列表预览、未读计数和通知中的发言会隐藏。"
        default:
            return "导出的 JSON 包含当前账号的点赞、收藏、已看记录、来源、SwipeGram 设置、资料显示选项、隐藏设置项、本地屏蔽列表等；SwipeGram 设置和屏蔽列表按账号独立保存，备份按当前账号导出；字体文件不包含在备份中，需在新设备重新导入。导入时合并：点赞和收藏按消息去重，来源取并集，设置覆盖。"
        }
    }

    private func listTitleFont() -> UIFont {
        return Font.regular(self.presentationData.listsFontSize.baseDisplaySize)
    }

    private func listDetailFont() -> UIFont {
        return Font.regular(max(11.0, self.presentationData.listsFontSize.baseDisplaySize - 4.0))
    }

    private func configureFeatureCell(_ cell: UITableViewCell, theme: PresentationTheme) {
        cell.accessoryType = .disclosureIndicator
        cell.selectionStyle = .default
        cell.backgroundColor = theme.list.itemBlocksBackgroundColor
        cell.textLabel?.font = self.listTitleFont()
        cell.textLabel?.textColor = theme.list.itemPrimaryTextColor
        cell.detailTextLabel?.font = self.listDetailFont()
        cell.detailTextLabel?.textColor = theme.list.itemSecondaryTextColor
    }

    private func configureSwitchCell(_ cell: UITableViewCell, title: String, iconName: String, isOn: Bool, tag: Int, theme: PresentationTheme) {
        cell.selectionStyle = .none
        cell.backgroundColor = theme.list.itemBlocksBackgroundColor
        cell.textLabel?.text = title
        cell.textLabel?.font = self.listTitleFont()
        cell.textLabel?.textColor = theme.list.itemPrimaryTextColor
        cell.imageView?.image = self.iconImage(iconName, color: theme.list.itemAccentColor)
        cell.imageView?.tintColor = theme.list.itemAccentColor
        let toggle = UISwitch()
        toggle.onTintColor = theme.list.itemAccentColor
        toggle.tag = tag
        toggle.isOn = isOn
        toggle.addTarget(self, action: #selector(self.switchChanged(_:)), for: .valueChanged)
        cell.accessoryView = toggle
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
        if indexPath.section == 0 {
            let cell: UITableViewCell
            if let dequeued = tableView.dequeueReusableCell(withIdentifier: "featureCell") {
                cell = dequeued
            } else {
                cell = UITableViewCell(style: .subtitle, reuseIdentifier: "featureCell")
            }
            self.configureFeatureCell(cell, theme: theme)
            let otherAccounts = self.accountsAndPeers?.1 ?? []
            if indexPath.row < otherAccounts.count {
                let (accountContext, peer, unread) = otherAccounts[indexPath.row]
                cell.textLabel?.text = peer.compactDisplayTitle
                var detail = peer.addressName.map { "@\($0)" } ?? "账号 \(accountContext.account.id.int64)"
                if unread > 0 {
                    detail += " · \(unread) 条未读"
                }
                detail += " · 点击切换"
                cell.detailTextLabel?.text = detail
                cell.imageView?.image = self.iconImage("person.crop.circle", color: theme.list.itemAccentColor)
                cell.imageView?.tintColor = theme.list.itemAccentColor
            } else if indexPath.row == otherAccounts.count {
                cell.textLabel?.text = "添加账号"
                cell.detailTextLabel?.text = "登录另一个 Telegram 账号"
                cell.imageView?.image = self.iconImage("plus.circle.fill", color: theme.list.itemAccentColor)
                cell.imageView?.tintColor = theme.list.itemAccentColor
            } else {
                cell.textLabel?.text = "退出当前账号"
                cell.detailTextLabel?.text = "显示原生退出确认选项"
                cell.imageView?.image = self.iconImage("rectangle.portrait.and.arrow.right", color: .systemRed)
                cell.imageView?.tintColor = .systemRed
            }
            return cell
        }

        if indexPath.section == 1 {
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

        if indexPath.section == 2 {
            if indexPath.row == 0 {
                let cell = tableView.dequeueReusableCell(withIdentifier: "switchCell", for: indexPath)
                self.configureSwitchCell(cell, title: "三击消息转发", iconName: "hand.tap", isOn: self.swipeGram.isTripleTapForwardEnabled, tag: 10, theme: theme)
                return cell
            }
            if indexPath.row == 1 {
                let cell = tableView.dequeueReusableCell(withIdentifier: "switchCell", for: indexPath)
                self.configureSwitchCell(cell, title: "隐藏语音按钮", iconName: "mic.slash.fill", isOn: self.swipeGram.hidesVoiceButton, tag: 11, theme: theme)
                return cell
            }
            if indexPath.row == 3 {
                let cell = tableView.dequeueReusableCell(withIdentifier: "switchCell", for: indexPath)
                self.configureSwitchCell(cell, title: "低发热模式", iconName: "leaf.fill", isOn: self.swipeGram.isLowHeatModeEnabled, tag: 12, theme: theme)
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
            cell.detailTextLabel?.text = self.swipeGram.galleryPagingMode.title
            cell.imageView?.image = self.iconImage("arrow.up.arrow.down", color: theme.list.itemAccentColor)
            cell.imageView?.tintColor = theme.list.itemAccentColor
            return cell
        }

        if indexPath.section == 3 {
            if indexPath.row == 0 {
                let cell: UITableViewCell
                if let dequeued = tableView.dequeueReusableCell(withIdentifier: "fontSizeCell") {
                    cell = dequeued
                } else {
                    cell = UITableViewCell(style: .subtitle, reuseIdentifier: "fontSizeCell")
                }
                cell.selectionStyle = .none
                cell.backgroundColor = theme.list.itemBlocksBackgroundColor
                cell.textLabel?.text = "全局字体大小"
                cell.textLabel?.font = self.listTitleFont()
                cell.textLabel?.textColor = theme.list.itemPrimaryTextColor
                cell.detailTextLabel?.font = self.listDetailFont()
                cell.detailTextLabel?.textColor = theme.list.itemSecondaryTextColor
                let currentFontSize = self.presentationData.chatFontSize
                cell.detailTextLabel?.text = "\(Int(currentFontSize.baseDisplaySize)) pt"
                cell.imageView?.image = self.iconImage("textformat.size", color: theme.list.itemAccentColor)
                cell.imageView?.tintColor = theme.list.itemAccentColor
                let slider = UISlider(frame: CGRect(x: 0.0, y: 0.0, width: 150.0, height: 31.0))
                slider.minimumValue = 0.0
                slider.maximumValue = Float(swipeGramFontSizes.count - 1)
                slider.isContinuous = true
                slider.value = Float(swipeGramFontSizeIndex(currentFontSize))
                slider.minimumTrackTintColor = theme.list.itemAccentColor
                slider.maximumTrackTintColor = theme.list.itemSecondaryTextColor
                slider.addTarget(self, action: #selector(self.fontSizeSliderChanged(_:)), for: .valueChanged)
                slider.addTarget(self, action: #selector(self.fontSizeSliderEditingEnded(_:)), for: [.touchUpInside, .touchUpOutside, .touchCancel])
                cell.accessoryView = slider
                return cell
            }
            let cell: UITableViewCell
            if let dequeued = tableView.dequeueReusableCell(withIdentifier: "featureCell") {
                cell = dequeued
            } else {
                cell = UITableViewCell(style: .subtitle, reuseIdentifier: "featureCell")
            }
            self.configureFeatureCell(cell, theme: theme)
            cell.textLabel?.text = "自定义字体"
            if let activeFont = SwipeGramFontManager.activeFontRecord {
                cell.detailTextLabel?.text = "当前：\(activeFont.displayName)"
            } else {
                cell.detailTextLabel?.text = "当前：系统默认"
            }
            cell.imageView?.image = self.iconImage("character", color: theme.list.itemAccentColor)
            cell.imageView?.tintColor = theme.list.itemAccentColor
            return cell
        }

        if indexPath.section == 4 {
            let cell = tableView.dequeueReusableCell(withIdentifier: "switchCell", for: indexPath)
            switch indexPath.row {
            case 0:
                self.configureSwitchCell(cell, title: "显示“通话”标签", iconName: "phone.fill", isOn: self.tabSettings.showCallsTab, tag: 0, theme: theme)
            case 1:
                self.configureSwitchCell(cell, title: "显示“动态”标签", iconName: "newspaper", isOn: self.tabSettings.showNewsTab, tag: 1, theme: theme)
            default:
                self.configureSwitchCell(cell, title: "显示“联系人”标签", iconName: "person.2.fill", isOn: self.tabSettings.showContactsTab, tag: 2, theme: theme)
            }
            return cell
        }

        if indexPath.section == 5 {
            switch indexPath.row {
            case 0:
                let cell = tableView.dequeueReusableCell(withIdentifier: "switchCell", for: indexPath)
                self.configureSwitchCell(cell, title: "隐藏赞助广告", iconName: "nosign", isOn: self.swipeGram.hidesSponsoredMessages, tag: 20, theme: theme)
                return cell
            case 1:
                let cell = tableView.dequeueReusableCell(withIdentifier: "switchCell", for: indexPath)
                self.configureSwitchCell(cell, title: "资料页显示 TGID", iconName: "number", isOn: self.swipeGram.showsUserIDInProfile, tag: 21, theme: theme)
                return cell
            case 2:
                let cell = tableView.dequeueReusableCell(withIdentifier: "switchCell", for: indexPath)
                self.configureSwitchCell(cell, title: "资料页显示 DC", iconName: "server.rack", isOn: self.swipeGram.showsUserDCInProfile, tag: 22, theme: theme)
                return cell
            case 3:
                let cell = tableView.dequeueReusableCell(withIdentifier: "switchCell", for: indexPath)
                self.configureSwitchCell(cell, title: "资料页显示注册日期", iconName: "calendar", isOn: self.swipeGram.showsRegistrationDateInProfile, tag: 23, theme: theme)
                return cell
            case 4:
                let cell = tableView.dequeueReusableCell(withIdentifier: "switchCell", for: indexPath)
                self.configureSwitchCell(cell, title: "隐藏设置页手机号", iconName: "phone.down.fill", isOn: self.swipeGram.hidesPhoneNumberInSettings, tag: 24, theme: theme)
                return cell
            default:
                let cell: UITableViewCell
                if let dequeued = tableView.dequeueReusableCell(withIdentifier: "featureCell") {
                    cell = dequeued
                } else {
                    cell = UITableViewCell(style: .subtitle, reuseIdentifier: "featureCell")
                }
                self.configureFeatureCell(cell, theme: theme)
                if indexPath.row == 5 {
                    cell.textLabel?.text = "隐藏设置页项目"
                    let count = self.swipeGram.hiddenSettingsItems.count
                    cell.detailTextLabel?.text = count == 0 ? "未隐藏任何项目" : "已隐藏 \(count) 项"
                    cell.imageView?.image = self.iconImage("eye.slash", color: theme.list.itemAccentColor)
                } else {
                    cell.textLabel?.text = "本地屏蔽用户"
                    let count = self.swipeGram.blockedUserIds.count
                    cell.detailTextLabel?.text = count == 0 ? "未屏蔽任何 TGID" : "已屏蔽 \(count) 个 TGID"
                    cell.imageView?.image = self.iconImage("person.crop.circle.badge.xmark", color: theme.list.itemAccentColor)
                }
                cell.imageView?.tintColor = theme.list.itemAccentColor
                return cell
            }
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
            let otherAccounts = self.accountsAndPeers?.1 ?? []
            if indexPath.row < otherAccounts.count {
                self.context.sharedContext.switchToAccount(id: otherAccounts[indexPath.row].0.account.id, fromSettingsController: nil, withChatListController: nil)
            } else if indexPath.row == otherAccounts.count {
                self.handleAddAccount()
            } else {
                self.handleLogoutCurrentAccount()
            }
            return
        }
        if indexPath.section == 1 {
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
        if indexPath.section == 2 && indexPath.row == 2 {
            self.showGalleryPagingModePicker(indexPath: indexPath)
            return
        }
        if indexPath.section == 3 && indexPath.row == 1 {
            self.pushScreen(SwipeGramFontsController(context: self.context))
            return
        }
        if indexPath.section == 5 {
            if indexPath.row == 5 {
                self.pushScreen(SwipeGramHiddenSettingsController(context: self.context))
            } else if indexPath.row == 6 {
                self.pushScreen(SwipeGramBlockedUsersController(context: self.context))
            }
            return
        }
        if indexPath.section == 6 {
            if indexPath.row == 0 {
                self.handleExport()
            } else {
                self.handleImport()
            }
        }
    }

    private func handleAddAccount() {
        let _ = (activeAccountsAndPeers(context: self.context)
        |> take(1)
        |> deliverOnMainQueue).startStandalone(next: { [weak self] accountAndPeer, accountsAndPeers in
            guard let self else {
                return
            }
            var maximumAvailableAccounts: Int = 3
            if accountAndPeer?.1.isPremium == true && !self.context.account.testingEnvironment {
                maximumAvailableAccounts = 4
            }
            var count: Int = 1
            for (accountContext, peer, _) in accountsAndPeers {
                if !accountContext.account.testingEnvironment {
                    if peer.isPremium {
                        maximumAvailableAccounts = 4
                    }
                    count += 1
                }
            }
            if count >= maximumAvailableAccounts {
                var replaceImpl: ((ViewController) -> Void)?
                let controller = PremiumLimitScreen(context: self.context, subject: .accounts, count: Int32(count), action: {
                    let controller = PremiumIntroScreen(context: self.context, source: .accounts)
                    replaceImpl?(controller)
                    return true
                })
                replaceImpl = { [weak controller] c in
                    controller?.replace(with: c)
                }
                if let navigationController = self.navigationController as? NavigationController {
                    navigationController.pushViewController(controller, animated: true)
                }
            } else {
                self.context.sharedContext.beginNewAuth(testingEnvironment: self.context.account.testingEnvironment)
            }
        })
    }

    private func handleLogoutCurrentAccount() {
        let _ = (self.context.engine.data.get(TelegramEngine.EngineData.Item.Peer.Peer(id: self.context.account.peerId))
        |> deliverOnMainQueue).startStrict(next: { [weak self] peer in
            guard let self, let navigationController = self.navigationController as? NavigationController else {
                return
            }
            var phoneNumber = ""
            if let peer, case let .user(user) = peer {
                phoneNumber = user.phone ?? ""
            }
            navigationController.pushViewController(logoutOptionsController(context: self.context, navigationController: navigationController, canAddAccounts: true, phoneNumber: phoneNumber), animated: true)
        })
    }

    private func showGalleryPagingModePicker(indexPath: IndexPath) {
        let alert = UIAlertController(title: "画廊上下滑", message: nil, preferredStyle: .actionSheet)
        for mode in SwipeGramGalleryPagingMode.allCases {
            alert.addAction(UIAlertAction(title: mode.title, style: .default, handler: { [weak self] _ in
                self?.swipeGram.galleryPagingMode = mode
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
        case 10:
            self.swipeGram.isTripleTapForwardEnabled = sender.isOn
        case 11:
            self.swipeGram.hidesVoiceButton = sender.isOn
        case 12:
            self.swipeGram.isLowHeatModeEnabled = sender.isOn
        case 20:
            self.swipeGram.hidesSponsoredMessages = sender.isOn
        case 21:
            self.swipeGram.showsUserIDInProfile = sender.isOn
        case 22:
            self.swipeGram.showsUserDCInProfile = sender.isOn
        case 23:
            self.swipeGram.showsRegistrationDateInProfile = sender.isOn
        case 24:
            self.swipeGram.hidesPhoneNumberInSettings = sender.isOn
        default:
            break
        }
        HapticFeedback().tap()
    }

    @objc private func fontSizeSliderChanged(_ sender: UISlider) {
        self.isAdjustingFontSize = true
        let index = max(0, min(swipeGramFontSizes.count - 1, Int(round(sender.value))))
        sender.value = Float(index)
        let fontSize = swipeGramFontSizes[index]
        if let cell = self.tableView.cellForRow(at: IndexPath(row: 0, section: 3)) {
            cell.detailTextLabel?.text = "\(Int(fontSize.baseDisplaySize)) pt"
        }
        let _ = (updatePresentationThemeSettingsInteractively(accountManager: self.context.sharedContext.accountManager, { current in
            var current = current
            current.useSystemFont = false
            current.fontSize = fontSize
            current.listsFontSize = fontSize
            return current
        })).start()
    }

    @objc private func fontSizeSliderEditingEnded(_ sender: UISlider) {
        self.isAdjustingFontSize = false
        self.tableView.reloadData()
    }

    private func updateFontSizeCell() {
        guard let cell = self.tableView.cellForRow(at: IndexPath(row: 0, section: 3)) else {
            return
        }
        cell.detailTextLabel?.text = "\(Int(self.presentationData.chatFontSize.baseDisplaySize)) pt"
        if let slider = cell.accessoryView as? UISlider {
            slider.value = Float(swipeGramFontSizeIndex(self.presentationData.chatFontSize))
        }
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
        self.sourceStore = SwipeVideoSourceStore(accountId: self.context.account.id.int64)
        self.likedStore = SwipeLikedVideoStore(context: self.context)
        self.tableView.reloadData()
        self.showAlert(title: "导入成功", message: "已合并 \(result.accountCount) 个账号的数据：\(result.mergedLikedCount) 条点赞、\(result.mergedFavoriteCount) 条收藏，以及来源、设置、资料显示、屏蔽列表与隐藏设置项。")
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
