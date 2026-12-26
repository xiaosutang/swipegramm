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

final class SwipeVideoFeedOverlayView: UIView {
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

    private let topGradientLayer = CAGradientLayer()
    private let bottomGradientLayer = CAGradientLayer()
    private let sourceButton = SwipeGlassButton(iconName: "slider.horizontal.3", pointSize: 18.0, diameter: 44.0)
    private let likeButton = SwipeGlassButton(iconName: "heart", pointSize: 21.0)
    private let favoriteButton = SwipeGlassButton(iconName: "bookmark", pointSize: 21.0)
    private let commentButton = SwipeGlassButton(iconName: "bubble.right.fill", pointSize: 19.0)
    private let saveButton = SwipeGlassButton(iconName: "square.and.arrow.down", pointSize: 20.0)
    private let sourceLabel = UILabel()
    private let captionLabel = UILabel()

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

        self.addSubview(self.sourceButton)
        self.addSubview(self.likeButton)
        self.addSubview(self.favoriteButton)
        self.addSubview(self.commentButton)
        self.addSubview(self.saveButton)

        self.sourceButton.accessibilityLabel = "来源管理"
        self.likeButton.accessibilityLabel = "点赞"
        self.favoriteButton.accessibilityLabel = "收藏"
        self.commentButton.accessibilityLabel = "评论"
        self.saveButton.accessibilityLabel = "保存到相册"

        self.sourceButton.onTap = { [weak self] in self?.onSourceTap?() }
        self.likeButton.onTap = { [weak self] in self?.onLike?() }
        self.favoriteButton.onTap = { [weak self] in self?.onFavorite?() }
        self.commentButton.onTap = { [weak self] in self?.onComment?() }
        self.saveButton.onTap = { [weak self] in self?.onSave?() }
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

        let sourceSize = self.sourceButton.bounds.size
        self.sourceButton.frame = CGRect(x: size.width - safeInsets.right - 16.0 - sourceSize.width, y: safeInsets.top + 12.0, width: sourceSize.width, height: sourceSize.height)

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
    }

    func setContentVisible(_ visible: Bool) {
        self.sourceLabel.isHidden = !visible
        self.captionLabel.isHidden = !visible
        self.likeButton.isHidden = !visible
        self.favoriteButton.isHidden = !visible
        self.commentButton.isHidden = !visible
        self.saveButton.isHidden = !visible
        self.bottomGradientLayer.isHidden = !visible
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
        let buttons: [SwipeGlassButton] = [self.sourceButton, self.likeButton, self.favoriteButton, self.commentButton, self.saveButton]
        for button in buttons {
            button.updateAppearance(presentationData: presentationData)
        }
    }
}
