import Foundation
import UIKit
import AsyncDisplayKit
import Display
import SwiftSignalKit
import AccountContext
import TelegramPresentationData
import UniformTypeIdentifiers

final class SwipeGramFontsController: ViewController, UITableViewDataSource, UITableViewDelegate, UIDocumentPickerDelegate {
    private let context: AccountContext
    private var presentationData: PresentationData
    private var presentationDataDisposable: Disposable?

    private let tableView = UITableView(frame: .zero, style: .insetGrouped)
    private var lastTopInset: CGFloat = 0.0
    private var records: [SwipeGramFontRecord] = []

    init(context: AccountContext) {
        self.context = context
        self.presentationData = context.sharedContext.currentPresentationData.with { $0 }
        self.records = SwipeGramFontManager.registerStoredFonts()

        super.init(navigationBarPresentationData: NavigationBarPresentationData(presentationTheme: self.presentationData.theme, presentationStrings: self.presentationData.strings))

        self.statusBar.statusBarStyle = self.presentationData.theme.rootController.statusBarStyle.style
        self.title = "自定义字体"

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

        self.records = SwipeGramFontManager.registerStoredFonts()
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

    private func iconImage(_ name: String, color: UIColor) -> UIImage? {
        let configuration = UIImage.SymbolConfiguration(pointSize: 21.0, weight: .medium)
        return UIImage(systemName: name, withConfiguration: configuration)?.withTintColor(color, renderingMode: .alwaysOriginal)
    }

    func numberOfSections(in tableView: UITableView) -> Int {
        return 2
    }

    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        if section == 0 {
            return 1 + self.records.count
        }
        return 1
    }

    func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? {
        if section == 0 {
            return "选择字体"
        }
        return "导入字体"
    }

    func tableView(_ tableView: UITableView, titleForFooterInSection section: Int) -> String? {
        if section == 0 {
            return "选择后新打开的界面立即使用新字体；部分已打开的聊天、系统选择器或原生控件可能需要重新进入或重启 App 后完全生效。"
        }
        return nil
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
        if let dequeued = tableView.dequeueReusableCell(withIdentifier: "fontCell") {
            cell = dequeued
        } else {
            cell = UITableViewCell(style: .subtitle, reuseIdentifier: "fontCell")
        }
        cell.backgroundColor = theme.list.itemBlocksBackgroundColor
        cell.textLabel?.textColor = theme.list.itemPrimaryTextColor
        cell.detailTextLabel?.textColor = theme.list.itemSecondaryTextColor
        cell.detailTextLabel?.font = self.listDetailFont()
        cell.imageView?.image = nil
        cell.imageView?.tintColor = theme.list.itemAccentColor
        cell.accessoryType = .none

        if indexPath.section == 0 {
            cell.selectionStyle = .default
            if indexPath.row == 0 {
                cell.textLabel?.text = "系统默认"
                cell.textLabel?.font = UIFont.systemFont(ofSize: self.presentationData.listsFontSize.baseDisplaySize)
                cell.detailTextLabel?.text = "跟随系统字体"
                if SwipeGramFontManager.activeFontFileName == nil {
                    cell.accessoryType = .checkmark
                }
            } else if indexPath.row - 1 < self.records.count {
                let record = self.records[indexPath.row - 1]
                cell.textLabel?.text = record.displayName
                cell.textLabel?.font = UIFont(name: record.postScriptName, size: self.presentationData.listsFontSize.baseDisplaySize) ?? self.listTitleFont()
                cell.detailTextLabel?.text = record.postScriptName
                if SwipeGramFontManager.activeFontFileName == record.fileName {
                    cell.accessoryType = .checkmark
                }
            }
            return cell
        }

        cell.selectionStyle = .default
        cell.accessoryType = .disclosureIndicator
        cell.textLabel?.text = "从文件导入字体"
        cell.textLabel?.font = self.listTitleFont()
        cell.detailTextLabel?.text = "支持 .ttf / .otf / .ttc，导入后全局生效"
        cell.imageView?.image = self.iconImage("square.and.arrow.down", color: theme.list.itemAccentColor)
        cell.imageView?.tintColor = theme.list.itemAccentColor
        return cell
    }

    func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        if indexPath.section == 0 {
            if indexPath.row == 0 {
                SwipeGramFontManager.setActiveFont(fileName: nil)
                self.tableView.reloadData()
            } else if indexPath.row - 1 < self.records.count {
                let record = self.records[indexPath.row - 1]
                SwipeGramFontManager.setActiveFont(fileName: record.fileName)
                self.tableView.reloadData()
            }
            return
        }
        self.openFontPicker()
    }

    func tableView(_ tableView: UITableView, trailingSwipeActionsConfigurationForRowAt indexPath: IndexPath) -> UISwipeActionsConfiguration? {
        guard indexPath.section == 0, indexPath.row > 0, indexPath.row - 1 < self.records.count else {
            return nil
        }
        let record = self.records[indexPath.row - 1]
        let action = UIContextualAction(style: .destructive, title: "删除", handler: { [weak self] _, _, completion in
            guard let self else {
                completion(false)
                return
            }
            SwipeGramFontManager.removeFont(fileName: record.fileName)
            self.records = SwipeGramFontManager.registerStoredFonts()
            self.tableView.reloadData()
            completion(true)
        })
        action.backgroundColor = .systemRed
        return UISwipeActionsConfiguration(actions: [action])
    }

    private func openFontPicker() {
        var types: [UTType] = [.font]
        for ext in SwipeGramFontManager.supportedExtensions {
            if let type = UTType(filenameExtension: ext) {
                types.append(type)
            }
        }
        let picker = UIDocumentPickerViewController(forOpeningContentTypes: types, asCopy: true)
        picker.delegate = self
        picker.allowsMultipleSelection = false
        self.context.sharedContext.applicationBindings.presentNativeController(picker)
    }

    func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
        guard let url = urls.first else {
            return
        }
        controller.dismiss(animated: true, completion: { [weak self] in
            self?.importFont(from: url)
        })
    }

    private func importFont(from url: URL) {
        do {
            let record = try SwipeGramFontManager.importFont(from: url)
            SwipeGramFontManager.setActiveFont(fileName: record.fileName)
            self.records = SwipeGramFontManager.registerStoredFonts()
            self.tableView.reloadData()
            self.showAlert(title: "字体已导入", message: "已应用「\(record.displayName)」。新打开的界面立即生效，部分已打开的界面或系统控件可能需要重新进入或重启 App 后完全生效。")
        } catch {
            self.showAlert(title: "导入失败", message: error.localizedDescription)
        }
    }

    private func showAlert(title: String, message: String) {
        let alert = UIAlertController(title: title, message: message, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "好", style: .default, handler: nil))
        self.context.sharedContext.applicationBindings.presentNativeController(alert)
    }
}