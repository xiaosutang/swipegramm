import Foundation
import UIKit
import AsyncDisplayKit
import Display
import SwiftSignalKit
import Postbox
import TelegramCore
import AccountContext
import TelegramPresentationData
import PhotoResources

final class SwipeLikedVideosController: ViewController, UITableViewDataSource, UITableViewDelegate {
    private let context: AccountContext
    private var likedStore: SwipeLikedVideoStore
    private var groups: [SwipeLikedMonthGroup] = []

    private var presentationData: PresentationData
    private var presentationDataDisposable: Disposable?

    private let tableView = UITableView(frame: .zero, style: .insetGrouped)
    private var lastTopInset: CGFloat = 0.0
    private let emptyLabel = UILabel()
    private let playButtonItem: UIBarButtonItem

    init(context: AccountContext) {
        self.context = context
        self.likedStore = SwipeLikedVideoStore(context: context)
        self.presentationData = context.sharedContext.currentPresentationData.with { $0 }
        self.playButtonItem = UIBarButtonItem(image: UIImage(systemName: "play.fill"), style: .plain, target: nil, action: nil)

        super.init(navigationBarPresentationData: NavigationBarPresentationData(presentationTheme: self.presentationData.theme, presentationStrings: self.presentationData.strings))

        self.statusBar.statusBarStyle = self.presentationData.theme.rootController.statusBarStyle.style
        self.title = "点赞的视频"
        self.playButtonItem.target = self
        self.playButtonItem.action = #selector(self.playAllPressed)
        self.playButtonItem.accessibilityLabel = "播放全部点赞视频"
        self.navigationItem.rightBarButtonItem = self.playButtonItem

        self.tableView.dataSource = self
        self.tableView.delegate = self
        self.tableView.backgroundColor = self.presentationData.theme.list.blocksBackgroundColor
        self.tableView.alwaysBounceVertical = true
        self.tableView.contentInsetAdjustmentBehavior = .never

        self.emptyLabel.text = "还没有点赞的视频\n在短视频中点赞后会出现在这里"
        self.emptyLabel.textAlignment = .center
        self.emptyLabel.numberOfLines = 0
        self.emptyLabel.font = .systemFont(ofSize: 15.0, weight: .medium)
        self.emptyLabel.textColor = self.presentationData.theme.list.itemSecondaryTextColor
        self.emptyLabel.isHidden = true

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

        self.reloadGroups()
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
        self.displayNode.view.addSubview(self.emptyLabel)
        self.displayNodeDidLoad()
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)

        self.reloadGroups()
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
        self.emptyLabel.frame = CGRect(x: 24.0, y: bounds.midY - 40.0, width: bounds.width - 48.0, height: 80.0)
    }

    private func applyPresentationData() {
        if self.isNodeLoaded {
            self.displayNode.backgroundColor = self.presentationData.theme.list.blocksBackgroundColor
        }
        self.tableView.backgroundColor = self.presentationData.theme.list.blocksBackgroundColor
        self.emptyLabel.textColor = self.presentationData.theme.list.itemSecondaryTextColor
        self.tableView.reloadData()
    }

    private func reloadGroups() {
        self.likedStore = SwipeLikedVideoStore(context: self.context)
        self.groups = self.likedStore.monthGroups()
        self.playButtonItem.isEnabled = !self.likedStore.items.isEmpty
        self.emptyLabel.isHidden = !self.groups.isEmpty
        self.tableView.reloadData()
    }

    @objc private func playAllPressed() {
        guard !self.likedStore.items.isEmpty else {
            return
        }
        self.pushScreen(SwipeVideoFeedController(context: self.context, mode: .liked(monthStart: nil)))
    }

    func numberOfSections(in tableView: UITableView) -> Int {
        return 1
    }

    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        return self.groups.count
    }

    func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? {
        if self.groups.isEmpty {
            return nil
        }
        return "按点赞月份"
    }

    func tableView(_ tableView: UITableView, titleForFooterInSection section: Int) -> String? {
        if self.groups.isEmpty {
            return nil
        }
        return "点击月份查看视频网格，右上角按钮可播放全部点赞视频。"
    }

    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let theme = self.presentationData.theme
        let cell: UITableViewCell
        if let dequeued = tableView.dequeueReusableCell(withIdentifier: "monthCell") {
            cell = dequeued
        } else {
            cell = UITableViewCell(style: .subtitle, reuseIdentifier: "monthCell")
        }
        let group = self.groups[indexPath.row]
        cell.textLabel?.text = group.title
        cell.textLabel?.textColor = theme.list.itemPrimaryTextColor
        cell.detailTextLabel?.textColor = theme.list.itemSecondaryTextColor
        cell.backgroundColor = theme.list.itemBlocksBackgroundColor
        cell.accessoryType = .disclosureIndicator
        cell.selectionStyle = .default
        let configuration = UIImage.SymbolConfiguration(pointSize: 20.0, weight: .medium)
        cell.imageView?.image = UIImage(systemName: "calendar", withConfiguration: configuration)?.withRenderingMode(.alwaysTemplate)
        cell.imageView?.tintColor = theme.list.itemAccentColor
        cell.detailTextLabel?.text = "\(group.items.count) 个视频"
        return cell
    }

    func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        guard indexPath.row < self.groups.count else {
            return
        }
        let group = self.groups[indexPath.row]
        self.pushScreen(SwipeLikedMonthController(context: self.context, monthStart: group.monthStart, monthTitle: group.title))
    }

    private func pushScreen(_ controller: ViewController) {
        if let navigationController = self.navigationController as? NavigationController {
            navigationController.pushViewController(controller)
        } else {
            self.present(controller, in: .window(.root))
        }
    }
}

final class SwipeLikedMonthController: ViewController, UICollectionViewDataSource, UICollectionViewDelegateFlowLayout {
    private let context: AccountContext
    private let monthStart: Date
    private var likedStore: SwipeLikedVideoStore
    private var refs: [SwipeLikedVideoRef] = []
    private var items: [SwipeVideoItem] = []

    private var presentationData: PresentationData
    private var presentationDataDisposable: Disposable?
    private var loadDisposable: Disposable?
    private var lastLayoutWidth: CGFloat = 0.0
    private var lastTopInset: CGFloat = 0.0

    private let collectionView: UICollectionView
    private let emptyLabel = UILabel()
    private let playButtonItem: UIBarButtonItem

    init(context: AccountContext, monthStart: Date, monthTitle: String) {
        self.context = context
        self.monthStart = monthStart
        self.likedStore = SwipeLikedVideoStore(context: context)
        self.presentationData = context.sharedContext.currentPresentationData.with { $0 }
        self.playButtonItem = UIBarButtonItem(image: UIImage(systemName: "play.fill"), style: .plain, target: nil, action: nil)

        let layout = UICollectionViewFlowLayout()
        layout.minimumLineSpacing = 10.0
        layout.minimumInteritemSpacing = 10.0
        layout.sectionInset = UIEdgeInsets(top: 12.0, left: 12.0, bottom: 24.0, right: 12.0)
        self.collectionView = UICollectionView(frame: .zero, collectionViewLayout: layout)

        super.init(navigationBarPresentationData: NavigationBarPresentationData(presentationTheme: self.presentationData.theme, presentationStrings: self.presentationData.strings))

        self.statusBar.statusBarStyle = self.presentationData.theme.rootController.statusBarStyle.style
        self.title = monthTitle
        self.playButtonItem.target = self
        self.playButtonItem.action = #selector(self.playPressed)
        self.playButtonItem.accessibilityLabel = "播放这个月的点赞视频"
        self.navigationItem.rightBarButtonItem = self.playButtonItem

        self.collectionView.dataSource = self
        self.collectionView.delegate = self
        self.collectionView.register(SwipeLikedVideoGridCell.self, forCellWithReuseIdentifier: "cell")
        self.collectionView.backgroundColor = self.presentationData.theme.list.blocksBackgroundColor
        self.collectionView.alwaysBounceVertical = true
        self.collectionView.contentInsetAdjustmentBehavior = .never

        self.emptyLabel.text = "这个月还没有点赞的视频"
        self.emptyLabel.textAlignment = .center
        self.emptyLabel.numberOfLines = 0
        self.emptyLabel.font = .systemFont(ofSize: 15.0, weight: .medium)
        self.emptyLabel.textColor = self.presentationData.theme.list.itemSecondaryTextColor
        self.emptyLabel.isHidden = true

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

        self.reloadItems()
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
        self.displayNode.view.addSubview(self.collectionView)
        self.displayNode.view.addSubview(self.emptyLabel)
        self.displayNodeDidLoad()
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)

        self.reloadItems()
    }

    override func containerLayoutUpdated(_ layout: ContainerViewLayout, transition: ContainedViewLayoutTransition) {
        super.containerLayoutUpdated(layout, transition: transition)

        let bounds = CGRect(origin: CGPoint(), size: layout.size)
        transition.updateFrame(node: self.displayNode, frame: bounds)

        let navigationBarHeight = self.navigationLayout(layout: layout).navigationFrame.maxY
        let wasAtTop = abs(self.collectionView.contentOffset.y + self.lastTopInset) < 1.0
        self.lastTopInset = navigationBarHeight
        self.collectionView.frame = bounds
        let insets = UIEdgeInsets(top: navigationBarHeight, left: 0.0, bottom: layout.safeInsets.bottom, right: 0.0)
        self.collectionView.contentInset = insets
        self.collectionView.scrollIndicatorInsets = insets
        if wasAtTop {
            self.collectionView.contentOffset = CGPoint(x: 0.0, y: -navigationBarHeight)
        }
        self.emptyLabel.frame = CGRect(x: 24.0, y: bounds.midY - 40.0, width: bounds.width - 48.0, height: 80.0)
        self.updateItemSize(width: bounds.width)
    }

    private func updateItemSize(width: CGFloat) {
        guard width > 0.0, width != self.lastLayoutWidth, let flowLayout = self.collectionView.collectionViewLayout as? UICollectionViewFlowLayout else {
            return
        }
        self.lastLayoutWidth = width
        let columns: CGFloat = width >= 600.0 ? 3.0 : 2.0
        let spacing: CGFloat = 10.0
        let sideInset: CGFloat = 12.0
        let available = width - sideInset * 2.0 - spacing * (columns - 1.0)
        let itemWidth = floor(max(1.0, available / columns))
        flowLayout.itemSize = CGSize(width: itemWidth, height: floor(itemWidth * 4.0 / 3.0))
        flowLayout.invalidateLayout()
    }

    private func applyPresentationData() {
        if self.isNodeLoaded {
            self.displayNode.backgroundColor = self.presentationData.theme.list.blocksBackgroundColor
        }
        self.collectionView.backgroundColor = self.presentationData.theme.list.blocksBackgroundColor
        self.emptyLabel.textColor = self.presentationData.theme.list.itemSecondaryTextColor
        self.collectionView.reloadData()
    }

    private func reloadItems() {
        self.likedStore = SwipeLikedVideoStore(context: self.context)
        self.refs = self.likedStore.refs(monthStart: self.monthStart)
        self.loadDisposable?.dispose()
        self.loadDisposable = nil

        let refs = self.refs
        if refs.isEmpty {
            self.items = []
            self.playButtonItem.isEnabled = false
            self.emptyLabel.isHidden = false
            self.collectionView.reloadData()
            return
        }

        self.playButtonItem.isEnabled = true
        self.emptyLabel.isHidden = true
        let ids = Set(refs.map { $0.id })
        let signal = self.context.engine.data.get(TelegramEngine.EngineData.Item.Messages.Messages(ids: ids))
        self.loadDisposable = (signal |> deliverOnMainQueue).startStrict(next: { [weak self] engineMessages in
            guard let self else {
                return
            }
            var messageById: [MessageId: Message] = [:]
            for (id, message) in engineMessages {
                messageById[id] = message._asMessage()
            }
            var result: [SwipeVideoItem] = []
            for ref in refs {
                if let message = messageById[ref.id], let file = swipeVideoFileForMessage(message) {
                    result.append(SwipeVideoItem(message: message, file: file, peerId: ref.peer, sourceTitle: ref.sourceTitle, caption: message.text, messageId: message.id, index: message.index))
                }
            }
            self.items = result
            self.playButtonItem.isEnabled = !result.isEmpty
            self.emptyLabel.isHidden = !result.isEmpty
            self.collectionView.reloadData()
        })
    }

    @objc private func playPressed() {
        guard !self.items.isEmpty else {
            return
        }
        self.pushScreen(SwipeVideoFeedController(context: self.context, mode: .liked(monthStart: self.monthStart)))
    }

    func collectionView(_ collectionView: UICollectionView, numberOfItemsInSection section: Int) -> Int {
        return self.items.count
    }

    func collectionView(_ collectionView: UICollectionView, cellForItemAt indexPath: IndexPath) -> UICollectionViewCell {
        let cell = collectionView.dequeueReusableCell(withReuseIdentifier: "cell", for: indexPath)
        if let gridCell = cell as? SwipeLikedVideoGridCell, indexPath.item < self.items.count {
            gridCell.configure(context: self.context, item: self.items[indexPath.item])
        }
        return cell
    }

    func collectionView(_ collectionView: UICollectionView, didSelectItemAt indexPath: IndexPath) {
        guard indexPath.item < self.items.count else {
            return
        }
        let item = self.items[indexPath.item]
        self.pushScreen(SwipeVideoFeedController(context: self.context, mode: .liked(monthStart: self.monthStart), startMessageId: item.messageId))
    }

    private func pushScreen(_ controller: ViewController) {
        if let navigationController = self.navigationController as? NavigationController {
            navigationController.pushViewController(controller)
        } else {
            self.present(controller, in: .window(.root))
        }
    }
}

final class SwipeLikedVideoGridCell: UICollectionViewCell {
    private let imageNode = TransformImageNode()
    private let placeholderView = UIView()
    private let gradientLayer = CAGradientLayer()
    private let playIconView = UIImageView()
    private let titleLabel = UILabel()
    private let captionLabel = UILabel()
    private var currentKey: String?
    private var currentImageSize: CGSize = CGSize(width: 1.0, height: 1.0)

    override init(frame: CGRect) {
        super.init(frame: frame)

        self.contentView.backgroundColor = UIColor(white: 0.08, alpha: 1.0)
        self.contentView.clipsToBounds = true
        self.contentView.layer.cornerRadius = 14.0

        self.placeholderView.backgroundColor = UIColor(white: 0.12, alpha: 1.0)
        self.contentView.addSubview(self.placeholderView)

        self.imageNode.contentMode = .scaleAspectFill
        self.imageNode.clipsToBounds = true
        self.contentView.addSubview(self.imageNode.view)

        self.gradientLayer.colors = [UIColor.clear.cgColor, UIColor(white: 0.0, alpha: 0.78).cgColor]
        self.gradientLayer.startPoint = CGPoint(x: 0.5, y: 0.35)
        self.gradientLayer.endPoint = CGPoint(x: 0.5, y: 1.0)
        self.contentView.layer.addSublayer(self.gradientLayer)

        self.playIconView.image = UIImage(systemName: "play.circle.fill", withConfiguration: UIImage.SymbolConfiguration(pointSize: 28.0, weight: .semibold))
        self.playIconView.tintColor = UIColor(white: 1.0, alpha: 0.95)
        self.playIconView.contentMode = .center
        self.contentView.addSubview(self.playIconView)

        self.titleLabel.font = .systemFont(ofSize: 13.0, weight: .semibold)
        self.titleLabel.textColor = .white
        self.titleLabel.numberOfLines = 1
        self.titleLabel.lineBreakMode = .byTruncatingTail
        self.contentView.addSubview(self.titleLabel)

        self.captionLabel.font = .systemFont(ofSize: 11.0, weight: .regular)
        self.captionLabel.textColor = UIColor(white: 1.0, alpha: 0.8)
        self.captionLabel.numberOfLines = 1
        self.captionLabel.lineBreakMode = .byTruncatingTail
        self.contentView.addSubview(self.captionLabel)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func layoutSubviews() {
        super.layoutSubviews()

        let bounds = self.contentView.bounds
        self.placeholderView.frame = bounds
        self.imageNode.frame = bounds
        if bounds.width > 0.0 && bounds.height > 0.0 {
            let imageSize = self.currentImageSize.aspectFilled(bounds.size)
            let apply = self.imageNode.asyncLayout()(TransformImageArguments(corners: ImageCorners(), imageSize: imageSize, boundingSize: bounds.size, intrinsicInsets: UIEdgeInsets()))
            apply()
        }
        self.gradientLayer.frame = bounds

        let playSize: CGFloat = 40.0
        self.playIconView.frame = CGRect(x: floor((bounds.width - playSize) / 2.0), y: floor((bounds.height - playSize) / 2.0) - 8.0, width: playSize, height: playSize)

        let textInset: CGFloat = 10.0
        let textWidth = max(0.0, bounds.width - textInset * 2.0)
        self.titleLabel.frame = CGRect(x: textInset, y: bounds.height - 40.0, width: textWidth, height: 16.0)
        self.captionLabel.frame = CGRect(x: textInset, y: bounds.height - 23.0, width: textWidth, height: 14.0)
    }

    override func prepareForReuse() {
        super.prepareForReuse()

        self.currentKey = nil
        self.imageNode.reset()
        self.titleLabel.text = nil
        self.captionLabel.text = nil
    }

    func configure(context: AccountContext, item: SwipeVideoItem) {
        let key = "\(item.messageId.peerId.toInt64()):\(item.messageId.namespace):\(item.messageId.id)"
        if let dimensions = item.file.dimensions, dimensions.width > 0, dimensions.height > 0 {
            self.currentImageSize = CGSize(width: CGFloat(dimensions.width), height: CGFloat(dimensions.height))
        } else {
            self.currentImageSize = CGSize(width: 1.0, height: 1.0)
        }
        if self.currentKey != key {
            self.currentKey = key
            self.imageNode.reset()
            let fileReference: FileMediaReference = .message(message: MessageReference(item.message), media: item.file)
            self.imageNode.setSignal(chatMessageVideoThumbnail(account: context.account, userLocation: .peer(item.message.id.peerId), fileReference: fileReference), attemptSynchronously: false)
        }
        self.titleLabel.text = item.sourceTitle
        self.captionLabel.text = item.caption
        self.captionLabel.isHidden = item.caption.isEmpty
        self.setNeedsLayout()
    }
}
