import Foundation
import UIKit
import TelegramPresentationData

final class SwipeGlassButton: UIControl {
    private let effectView: UIVisualEffectView
    private let iconView: UIImageView
    private let progressTrackLayer = CAShapeLayer()
    private let progressLayer = CAShapeLayer()

    private let iconPointSize: CGFloat

    var onTap: (() -> Void)?

    init(iconName: String, pointSize: CGFloat = 20.0, diameter: CGFloat = 48.0) {
        self.iconPointSize = pointSize
        if #available(iOS 26.0, *) {
            self.effectView = UIVisualEffectView(effect: UIGlassEffect(style: .regular))
        } else {
            self.effectView = UIVisualEffectView(effect: UIBlurEffect(style: .systemUltraThinMaterialDark))
        }
        self.iconView = UIImageView()

        super.init(frame: CGRect(x: 0.0, y: 0.0, width: diameter, height: diameter))

        self.isAccessibilityElement = true
        self.accessibilityTraits = .button

        self.effectView.isUserInteractionEnabled = false
        self.effectView.clipsToBounds = true
        self.addSubview(self.effectView)

        self.iconView.contentMode = .center
        self.iconView.tintColor = .white
        self.effectView.contentView.addSubview(self.iconView)

        self.progressTrackLayer.fillColor = UIColor.clear.cgColor
        self.progressTrackLayer.strokeColor = UIColor(white: 1.0, alpha: 0.25).cgColor
        self.progressTrackLayer.lineWidth = 3.0
        self.progressTrackLayer.isHidden = true
        self.layer.addSublayer(self.progressTrackLayer)

        self.progressLayer.fillColor = UIColor.clear.cgColor
        self.progressLayer.strokeColor = UIColor.white.cgColor
        self.progressLayer.lineWidth = 3.0
        self.progressLayer.lineCap = .round
        self.progressLayer.strokeEnd = 0.0
        self.progressLayer.isHidden = true
        self.layer.addSublayer(self.progressLayer)

        self.setIcon(iconName, tintColor: .white)

        self.addTarget(self, action: #selector(self.handleTap), for: .touchUpInside)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override var isHighlighted: Bool {
        didSet {
            self.alpha = self.isHighlighted ? 0.7 : 1.0
        }
    }

    override func layoutSubviews() {
        super.layoutSubviews()

        let bounds = self.bounds
        self.effectView.frame = bounds
        self.effectView.layer.cornerRadius = min(bounds.width, bounds.height) / 2.0
        self.iconView.frame = self.effectView.contentView.bounds

        let ringRect = bounds.insetBy(dx: 3.0, dy: 3.0)
        let ringPath = UIBezierPath(ovalIn: ringRect).cgPath
        self.progressTrackLayer.frame = bounds
        self.progressTrackLayer.path = ringPath
        self.progressLayer.frame = bounds
        self.progressLayer.path = ringPath
    }

    @objc private func handleTap() {
        self.onTap?()
    }

    func setIcon(_ name: String, tintColor: UIColor) {
        let configuration = UIImage.SymbolConfiguration(pointSize: self.iconPointSize, weight: .semibold)
        self.iconView.image = UIImage(systemName: name, withConfiguration: configuration)?.withRenderingMode(.alwaysTemplate)
        self.iconView.tintColor = tintColor
    }

    func setProgress(_ progress: Float?) {
        if let progress = progress {
            self.progressTrackLayer.isHidden = false
            self.progressLayer.isHidden = false
            self.progressLayer.strokeEnd = CGFloat(max(0.0, min(1.0, progress)))
            self.iconView.alpha = 0.3
        } else {
            self.progressTrackLayer.isHidden = true
            self.progressLayer.isHidden = true
            self.progressLayer.strokeEnd = 0.0
            self.iconView.alpha = 1.0
        }
    }

    func updateAppearance(presentationData: PresentationData) {
        self.effectView.overrideUserInterfaceStyle = presentationData.theme.overallDarkAppearance ? .dark : .light
    }
}

final class SwipeGlassPillButton: UIControl {
    private let effectView: UIVisualEffectView
    private let iconView: UIImageView
    private let titleLabel: UILabel
    private let iconSize: CGFloat = 16.0
    private let horizontalPadding: CGFloat = 14.0
    private let iconTitleSpacing: CGFloat = 6.0

    var onTap: (() -> Void)?

    init(iconName: String, title: String) {
        if #available(iOS 26.0, *) {
            self.effectView = UIVisualEffectView(effect: UIGlassEffect(style: .regular))
        } else {
            self.effectView = UIVisualEffectView(effect: UIBlurEffect(style: .systemUltraThinMaterialDark))
        }
        self.iconView = UIImageView()
        self.titleLabel = UILabel()

        super.init(frame: .zero)

        self.isAccessibilityElement = true
        self.accessibilityTraits = .button

        self.effectView.isUserInteractionEnabled = false
        self.effectView.clipsToBounds = true
        self.addSubview(self.effectView)

        self.iconView.contentMode = .center
        self.iconView.tintColor = .white
        self.effectView.contentView.addSubview(self.iconView)

        self.titleLabel.font = .systemFont(ofSize: 14.0, weight: .semibold)
        self.titleLabel.textColor = .white
        self.titleLabel.text = title
        self.effectView.contentView.addSubview(self.titleLabel)

        self.setContent(iconName: iconName, title: title)
        self.addTarget(self, action: #selector(self.handleTap), for: .touchUpInside)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override var isHighlighted: Bool {
        didSet {
            self.alpha = self.isHighlighted ? 0.7 : 1.0
        }
    }

    func setContent(iconName: String, title: String) {
        let configuration = UIImage.SymbolConfiguration(pointSize: 14.0, weight: .semibold)
        self.iconView.image = UIImage(systemName: iconName, withConfiguration: configuration)?.withRenderingMode(.alwaysTemplate)
        self.titleLabel.text = title
        self.accessibilityLabel = title
        self.setNeedsLayout()
    }

    func preferredSize() -> CGSize {
        let width = ceil(self.horizontalPadding * 2.0 + self.iconSize + self.iconTitleSpacing + self.titleWidth())
        return CGSize(width: max(96.0, width), height: 40.0)
    }

    private func titleWidth() -> CGFloat {
        let font = self.titleLabel.font ?? UIFont.systemFont(ofSize: 14.0, weight: .semibold)
        let text = self.titleLabel.text ?? ""
        let size = (text as NSString).size(withAttributes: [NSAttributedString.Key.font: font])
        return ceil(size.width)
    }

    override func layoutSubviews() {
        super.layoutSubviews()

        let bounds = self.bounds
        self.effectView.frame = bounds
        self.effectView.layer.cornerRadius = bounds.height / 2.0

        let titleWidth = self.titleWidth()
        let contentWidth = self.iconSize + self.iconTitleSpacing + titleWidth
        let startX = floor((bounds.width - contentWidth) / 2.0)
        self.iconView.frame = CGRect(x: startX, y: floor((bounds.height - self.iconSize) / 2.0), width: self.iconSize, height: self.iconSize)
        self.titleLabel.frame = CGRect(x: startX + self.iconSize + self.iconTitleSpacing, y: 0.0, width: titleWidth, height: bounds.height)
    }

    @objc private func handleTap() {
        self.onTap?()
    }

    func updateAppearance(presentationData: PresentationData) {
        self.effectView.overrideUserInterfaceStyle = presentationData.theme.overallDarkAppearance ? .dark : .light
    }
}

final class SwipeVideoFeedOverlayView: UIView {
    var onBack: (() -> Void)?
    var onToggleFullscreen: (() -> Void)?
    var onSourceTap: (() -> Void)?
    var onLike: (() -> Void)?
    var onFavorite: (() -> Void)?
    var onComment: (() -> Void)?
    var onSave: (() -> Void)?

    var safeInsets: UIEdgeInsets = .zero {
        didSet {
            if self.safeInsets != oldValue {
                self.setNeedsLayout()
            }
        }
    }

    var videoAspectRatio: CGFloat? {
        didSet {
            if self.videoAspectRatio != oldValue {
                self.updateFullscreenButtonVisibility()
                self.setNeedsLayout()
            }
        }
    }

    var isFullscreenLandscape: Bool = false {
        didSet {
            if self.isFullscreenLandscape != oldValue {
                self.updateFullscreenButtonContent()
                self.setNeedsLayout()
            }
        }
    }

    private let topGradientLayer = CAGradientLayer()
    private let bottomGradientLayer = CAGradientLayer()
    private let backButton = SwipeGlassButton(iconName: "chevron.left", pointSize: 20.0, diameter: 44.0)
    private let sourceButton = SwipeGlassButton(iconName: "slider.horizontal.3", pointSize: 18.0, diameter: 44.0)
    private let fullscreenButton = SwipeGlassPillButton(iconName: "arrow.up.left.and.arrow.down.right", title: "全屏观看")
    private let likeButton = SwipeGlassButton(iconName: "heart", pointSize: 21.0)
    private let favoriteButton = SwipeGlassButton(iconName: "bookmark", pointSize: 21.0)
    private let commentButton = SwipeGlassButton(iconName: "bubble.right.fill", pointSize: 19.0)
    private let saveButton = SwipeGlassButton(iconName: "square.and.arrow.down", pointSize: 20.0)
    private let sourceLabel = UILabel()
    private let captionLabel = UILabel()
    private let playbackIndicatorView = UIImageView()
    private var isContentVisible: Bool = true
    private var isChromeHidden: Bool = false
    private var isSourceButtonSuppressed: Bool = false

    override init(frame: CGRect) {
        super.init(frame: frame)

        self.backgroundColor = .clear

        self.topGradientLayer.colors = [UIColor(white: 0.0, alpha: 0.45).cgColor, UIColor(white: 0.0, alpha: 0.0).cgColor]
        self.topGradientLayer.startPoint = CGPoint(x: 0.5, y: 0.0)
        self.topGradientLayer.endPoint = CGPoint(x: 0.5, y: 1.0)
        self.layer.addSublayer(self.topGradientLayer)

        self.bottomGradientLayer.colors = [UIColor(white: 0.0, alpha: 0.0).cgColor, UIColor(white: 0.0, alpha: 0.65).cgColor]
        self.bottomGradientLayer.startPoint = CGPoint(x: 0.5, y: 0.0)
        self.bottomGradientLayer.endPoint = CGPoint(x: 0.5, y: 1.0)
        self.layer.addSublayer(self.bottomGradientLayer)

        self.sourceLabel.font = .systemFont(ofSize: 15.0, weight: .semibold)
        self.sourceLabel.textColor = .white
        self.sourceLabel.numberOfLines = 1
        self.sourceLabel.lineBreakMode = .byTruncatingTail
        self.sourceLabel.layer.shadowColor = UIColor.black.cgColor
        self.sourceLabel.layer.shadowOpacity = 0.6
        self.sourceLabel.layer.shadowRadius = 3.0
        self.sourceLabel.layer.shadowOffset = CGSize(width: 0.0, height: 1.0)
        self.addSubview(self.sourceLabel)

        self.captionLabel.font = .systemFont(ofSize: 14.0, weight: .regular)
        self.captionLabel.textColor = UIColor(white: 1.0, alpha: 0.9)
        self.captionLabel.numberOfLines = 2
        self.captionLabel.lineBreakMode = .byTruncatingTail
        self.captionLabel.layer.shadowColor = UIColor.black.cgColor
        self.captionLabel.layer.shadowOpacity = 0.6
        self.captionLabel.layer.shadowRadius = 3.0
        self.captionLabel.layer.shadowOffset = CGSize(width: 0.0, height: 1.0)
        self.addSubview(self.captionLabel)

        self.addSubview(self.backButton)
        self.addSubview(self.sourceButton)
        self.addSubview(self.likeButton)
        self.addSubview(self.favoriteButton)
        self.addSubview(self.commentButton)
        self.addSubview(self.saveButton)
        self.addSubview(self.fullscreenButton)
        self.fullscreenButton.isHidden = true

        self.playbackIndicatorView.contentMode = .center
        self.playbackIndicatorView.tintColor = .white
        self.playbackIndicatorView.isUserInteractionEnabled = false
        self.playbackIndicatorView.isHidden = true
        self.playbackIndicatorView.alpha = 0.0
        self.playbackIndicatorView.layer.shadowColor = UIColor.black.cgColor
        self.playbackIndicatorView.layer.shadowOpacity = 0.5
        self.playbackIndicatorView.layer.shadowRadius = 6.0
        self.playbackIndicatorView.layer.shadowOffset = CGSize(width: 0.0, height: 2.0)
        self.addSubview(self.playbackIndicatorView)

        self.backButton.accessibilityLabel = "返回"
        self.sourceButton.accessibilityLabel = "来源管理"
        self.likeButton.accessibilityLabel = "点赞"
        self.favoriteButton.accessibilityLabel = "收藏"
        self.commentButton.accessibilityLabel = "评论"
        self.saveButton.accessibilityLabel = "保存到相册"

        self.backButton.onTap = { [weak self] in self?.onBack?() }
        self.sourceButton.onTap = { [weak self] in self?.onSourceTap?() }
        self.likeButton.onTap = { [weak self] in self?.onLike?() }
        self.favoriteButton.onTap = { [weak self] in self?.onFavorite?() }
        self.commentButton.onTap = { [weak self] in self?.onComment?() }
        self.saveButton.onTap = { [weak self] in self?.onSave?() }
        self.fullscreenButton.onTap = { [weak self] in self?.onToggleFullscreen?() }
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        let view = super.hitTest(point, with: event)
        if view === self {
            return nil
        }
        return view
    }

    override func layoutSubviews() {
        super.layoutSubviews()

        let size = self.bounds.size
        let safeInsets = self.safeInsets

        let topBarHeight = safeInsets.top + 56.0
        self.topGradientLayer.frame = CGRect(x: 0.0, y: 0.0, width: size.width, height: topBarHeight)
        self.bottomGradientLayer.frame = CGRect(x: 0.0, y: size.height * 0.55, width: size.width, height: size.height * 0.45)

        let backSize = self.backButton.bounds.size
        self.backButton.frame = CGRect(x: safeInsets.left + 16.0, y: safeInsets.top + 12.0, width: backSize.width, height: backSize.height)

        let sourceSize = self.sourceButton.bounds.size
        self.sourceButton.frame = CGRect(x: size.width - safeInsets.right - 16.0 - sourceSize.width, y: safeInsets.top + 12.0, width: sourceSize.width, height: sourceSize.height)

        if let aspectRatio = self.videoAspectRatio, aspectRatio > 1.0 {
            let fullscreenSize = self.fullscreenButton.preferredSize()
            let boundsAspect = size.width / max(1.0, size.height)
            let fittedSize: CGSize
            if boundsAspect > aspectRatio {
                fittedSize = CGSize(width: size.height * aspectRatio, height: size.height)
            } else {
                fittedSize = CGSize(width: size.width, height: size.width / aspectRatio)
            }
            let videoMaxY = (size.height + fittedSize.height) / 2.0
            let maxY = size.height - safeInsets.bottom - fullscreenSize.height
            let buttonY = max(0.0, min(videoMaxY + 16.0, maxY))
            self.fullscreenButton.frame = CGRect(x: floor((size.width - fullscreenSize.width) / 2.0), y: buttonY, width: fullscreenSize.width, height: fullscreenSize.height)
        }

        let buttonSize: CGFloat = 48.0
        let buttonSpacing: CGFloat = 18.0
        let actionX = size.width - safeInsets.right - 14.0 - buttonSize
        let actionBottom = size.height - safeInsets.bottom - 116.0
        let buttons: [SwipeGlassButton] = [self.saveButton, self.commentButton, self.favoriteButton, self.likeButton]
        for (index, button) in buttons.enumerated() {
            let y = actionBottom - CGFloat(index) * (buttonSize + buttonSpacing) - buttonSize
            button.frame = CGRect(x: actionX, y: y, width: buttonSize, height: buttonSize)
        }

        let textLeft = safeInsets.left + 16.0
        let textRight = actionX - 12.0
        let textWidth = max(80.0, textRight - textLeft)
        let hasCaption = !(self.captionLabel.text ?? "").isEmpty
        let captionHeight: CGFloat = hasCaption ? 38.0 : 0.0
        let sourceHeight: CGFloat = 20.0
        let textBottom = size.height - safeInsets.bottom - 26.0
        self.captionLabel.frame = CGRect(x: textLeft, y: textBottom - captionHeight, width: textWidth, height: captionHeight)
        self.sourceLabel.frame = CGRect(x: textLeft, y: self.captionLabel.frame.minY - (hasCaption ? 4.0 : 0.0) - sourceHeight, width: textWidth, height: sourceHeight)

        let indicatorSize: CGFloat = 96.0
        self.playbackIndicatorView.frame = CGRect(x: floor((size.width - indicatorSize) / 2.0), y: floor((size.height - indicatorSize) / 2.0), width: indicatorSize, height: indicatorSize)
    }

    func setContentVisible(_ visible: Bool) {
        self.isContentVisible = visible
        self.updateChromeVisibility()
    }

    func setChromeHidden(_ hidden: Bool) {
        if self.isChromeHidden != hidden {
            self.isChromeHidden = hidden
            self.updateChromeVisibility()
        }
    }

    func setSourceButtonHidden(_ hidden: Bool) {
        if self.isSourceButtonSuppressed != hidden {
            self.isSourceButtonSuppressed = hidden
            self.updateChromeVisibility()
        }
    }

    private func updateChromeVisibility() {
        let chromeVisible = !self.isChromeHidden
        self.backButton.isHidden = !chromeVisible
        self.sourceButton.isHidden = !chromeVisible || self.isSourceButtonSuppressed
        self.topGradientLayer.isHidden = !chromeVisible

        let contentVisible = self.isContentVisible && chromeVisible
        self.sourceLabel.isHidden = !contentVisible
        self.captionLabel.isHidden = !contentVisible
        self.likeButton.isHidden = !contentVisible
        self.favoriteButton.isHidden = !contentVisible
        self.commentButton.isHidden = !contentVisible
        self.saveButton.isHidden = !contentVisible
        self.bottomGradientLayer.isHidden = !contentVisible
        self.updateFullscreenButtonVisibility()
    }

    private func updateFullscreenButtonVisibility() {
        let visible = self.isContentVisible && !self.isChromeHidden && (self.videoAspectRatio ?? 0.0) > 1.0
        self.fullscreenButton.isHidden = !visible
    }

    func showPlaybackIndicator(isPaused: Bool) {
        let configuration = UIImage.SymbolConfiguration(pointSize: 64.0, weight: .semibold)
        self.playbackIndicatorView.image = UIImage(systemName: isPaused ? "pause.fill" : "play.fill", withConfiguration: configuration)?.withRenderingMode(.alwaysTemplate)
        self.playbackIndicatorView.layer.removeAllAnimations()
        self.playbackIndicatorView.isHidden = false
        self.playbackIndicatorView.alpha = 0.95
        if isPaused {
            self.playbackIndicatorView.transform = CGAffineTransform(scaleX: 0.85, y: 0.85)
            UIView.animate(withDuration: 0.2, delay: 0.0, options: [.curveEaseOut], animations: {
                self.playbackIndicatorView.transform = .identity
            }, completion: nil)
        } else {
            self.playbackIndicatorView.transform = .identity
            UIView.animate(withDuration: 0.4, delay: 0.4, options: [.curveEaseOut], animations: {
                self.playbackIndicatorView.alpha = 0.0
            }, completion: { [weak self] _ in
                self?.playbackIndicatorView.isHidden = true
            })
        }
    }

    func hidePlaybackIndicator() {
        self.playbackIndicatorView.layer.removeAllAnimations()
        self.playbackIndicatorView.isHidden = true
        self.playbackIndicatorView.alpha = 0.0
        self.playbackIndicatorView.transform = .identity
    }

    func playLikeBurst(at point: CGPoint) {
        let width = self.bounds.width
        let height = self.bounds.height
        let clampedPoint = CGPoint(
            x: min(max(point.x, 32.0), max(32.0, width - 32.0)),
            y: min(max(point.y, 32.0), max(32.0, height - 32.0))
        )

        let bigConfiguration = UIImage.SymbolConfiguration(pointSize: 64.0, weight: .bold)
        let bigHeart = UIImageView(image: UIImage(systemName: "heart.fill", withConfiguration: bigConfiguration)?.withRenderingMode(.alwaysTemplate))
        bigHeart.tintColor = .systemRed
        bigHeart.contentMode = .center
        bigHeart.isUserInteractionEnabled = false
        bigHeart.frame = CGRect(x: clampedPoint.x - 48.0, y: clampedPoint.y - 48.0, width: 96.0, height: 96.0)
        bigHeart.transform = CGAffineTransform(scaleX: 0.3, y: 0.3)
        bigHeart.alpha = 0.0
        self.addSubview(bigHeart)
        UIView.animate(withDuration: 0.18, delay: 0.0, options: [.curveEaseOut], animations: {
            bigHeart.alpha = 1.0
            bigHeart.transform = CGAffineTransform(scaleX: 1.15, y: 1.15)
        }, completion: { _ in
            UIView.animate(withDuration: 0.28, delay: 0.12, options: [.curveEaseIn], animations: {
                bigHeart.alpha = 0.0
                bigHeart.transform = CGAffineTransform(scaleX: 1.4, y: 1.4).translatedBy(x: 0.0, y: -22.0)
            }, completion: { _ in
                bigHeart.removeFromSuperview()
            })
        })

        let smallConfiguration = UIImage.SymbolConfiguration(pointSize: 24.0, weight: .bold)
        let smallImage = UIImage(systemName: "heart.fill", withConfiguration: smallConfiguration)?.withRenderingMode(.alwaysTemplate)
        let tints: [UIColor] = [.systemRed, .systemPink, .systemRed, UIColor(red: 1.0, green: 0.32, blue: 0.42, alpha: 1.0), .systemPink, .systemRed]
        for index in 0 ..< 6 {
            let heartView = UIImageView(image: smallImage)
            heartView.tintColor = tints[index % tints.count]
            heartView.contentMode = .center
            heartView.isUserInteractionEnabled = false
            let angle = (CGFloat(index) / 6.0) * CGFloat.pi * 2.0 + CGFloat.random(in: -0.25 ... 0.25)
            let radius = CGFloat.random(in: 42.0 ... 78.0)
            let directionX = CGFloat(cos(Double(angle)))
            let directionY = CGFloat(sin(Double(angle)))
            let startX = clampedPoint.x + directionX * 18.0
            let startY = clampedPoint.y + directionY * 18.0
            let endX = clampedPoint.x + directionX * radius
            let endY = clampedPoint.y + directionY * radius - CGFloat.random(in: 30.0 ... 70.0)
            heartView.frame = CGRect(x: 0.0, y: 0.0, width: 40.0, height: 40.0)
            heartView.center = CGPoint(x: startX, y: startY)
            heartView.transform = CGAffineTransform(scaleX: 0.2, y: 0.2)
            heartView.alpha = 0.0
            self.addSubview(heartView)
            let delay = Double(index) * 0.025
            UIView.animate(withDuration: 0.22, delay: delay, options: [.curveEaseOut], animations: {
                heartView.alpha = 1.0
                heartView.transform = CGAffineTransform(scaleX: 1.1, y: 1.1)
            }, completion: nil)
            UIView.animate(withDuration: 0.55, delay: delay + 0.16, options: [.curveEaseOut], animations: {
                heartView.center = CGPoint(x: endX, y: endY)
                heartView.alpha = 0.0
                heartView.transform = CGAffineTransform(scaleX: 0.75, y: 0.75)
            }, completion: { _ in
                heartView.removeFromSuperview()
            })
        }
    }

    private func updateFullscreenButtonContent() {
        if self.isFullscreenLandscape {
            self.fullscreenButton.setContent(iconName: "arrow.down.right.and.arrow.up.left", title: "退出全屏")
        } else {
            self.fullscreenButton.setContent(iconName: "arrow.up.left.and.arrow.down.right", title: "全屏观看")
        }
    }

    func update(sourceTitle: String, caption: String, isLiked: Bool, isFavorited: Bool) {
        let textChanged = self.sourceLabel.text != sourceTitle || self.captionLabel.text != caption
        self.sourceLabel.text = sourceTitle
        self.captionLabel.text = caption
        self.likeButton.setIcon(isLiked ? "heart.fill" : "heart", tintColor: isLiked ? .systemRed : .white)
        self.favoriteButton.setIcon(isFavorited ? "bookmark.fill" : "bookmark", tintColor: isFavorited ? .systemYellow : .white)
        if textChanged {
            self.setNeedsLayout()
        }
    }

    func updateSaveState(progress: Float?, isSaved: Bool) {
        if let progress = progress {
            self.saveButton.setIcon("square.and.arrow.down", tintColor: .white)
            self.saveButton.setProgress(progress)
        } else if isSaved {
            self.saveButton.setProgress(nil)
            self.saveButton.setIcon("checkmark", tintColor: .systemGreen)
        } else {
            self.saveButton.setProgress(nil)
            self.saveButton.setIcon("square.and.arrow.down", tintColor: .white)
        }
    }

    func updatePresentationData(_ presentationData: PresentationData) {
        let buttons: [SwipeGlassButton] = [self.backButton, self.sourceButton, self.likeButton, self.favoriteButton, self.commentButton, self.saveButton]
        for button in buttons {
            button.updateAppearance(presentationData: presentationData)
        }
        self.fullscreenButton.updateAppearance(presentationData: presentationData)
    }
}
