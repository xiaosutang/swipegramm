import Foundation
import UIKit
import AsyncDisplayKit
import Display
import Postbox
import TelegramCore
import AccountContext
import UniversalMediaPlayer
import TelegramUniversalVideoContent
import GalleryUI

final class SwipeVideoFeedCell: UICollectionViewCell {
    private let hostNode = ASDisplayNode()
    private var videoNode: UniversalVideoNode?
    private var context: AccountContext?
    private var item: SwipeVideoItem?
    private var messageId: MessageId?
    private var videoDimensions: PixelDimensions?
    private var isUserPaused: Bool = false

    override init(frame: CGRect) {
        super.init(frame: frame)

        self.backgroundColor = .black
        self.contentView.backgroundColor = .black
        self.hostNode.backgroundColor = .black
        self.contentView.addSubview(self.hostNode.view)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func layoutSubviews() {
        super.layoutSubviews()

        let bounds = self.contentView.bounds
        self.hostNode.frame = bounds
        if let videoNode = self.videoNode, bounds.width > 0.0, bounds.height > 0.0 {
            let layout = self.aspectFitLayout(in: bounds)
            videoNode.frame = layout.frame
            videoNode.updateLayout(size: layout.frame.size, actualSize: layout.actualSize, transition: .immediate)
        }
    }

    private func aspectFitLayout(in bounds: CGRect) -> (frame: CGRect, actualSize: CGSize) {
        let sourceWidth = CGFloat(self.videoDimensions?.width ?? 0)
        let sourceHeight = CGFloat(self.videoDimensions?.height ?? 0)
        let aspectRatio: CGFloat
        if sourceWidth > 0.0 && sourceHeight > 0.0 {
            aspectRatio = sourceWidth / sourceHeight
        } else {
            aspectRatio = 9.0 / 16.0
        }

        let boundsSize = bounds.size
        let fittedSize: CGSize
        if boundsSize.width / boundsSize.height > aspectRatio {
            fittedSize = CGSize(width: boundsSize.height * aspectRatio, height: boundsSize.height)
        } else {
            fittedSize = CGSize(width: boundsSize.width, height: boundsSize.width / aspectRatio)
        }
        let frame = CGRect(
            x: (boundsSize.width - fittedSize.width) / 2.0,
            y: (boundsSize.height - fittedSize.height) / 2.0,
            width: fittedSize.width,
            height: fittedSize.height
        )
        let actualSize: CGSize
        if sourceWidth > 0.0 && sourceHeight > 0.0 {
            actualSize = CGSize(width: sourceWidth, height: sourceHeight)
        } else {
            actualSize = fittedSize
        }
        return (frame, actualSize)
    }

    func configure(context: AccountContext, item: SwipeVideoItem, isCurrent: Bool) {
        if self.messageId == item.messageId, self.item != nil {
            self.setCurrent(isCurrent)
            return
        }
        self.clearVideo()
        self.context = context
        self.item = item
        self.messageId = item.messageId
        self.videoDimensions = item.file.dimensions
        if !self.isLowHeatModeEnabled {
            self.attachVideoIfNeeded()
        }
        self.setCurrent(isCurrent)
    }

    private var isLowHeatModeEnabled: Bool {
        guard let context = self.context else {
            return false
        }
        return SwipeGramSettings.forAccount(context.account.id.int64).isLowHeatModeEnabled
    }

    private func attachVideoIfNeeded() {
        if self.videoNode != nil {
            return
        }
        guard let context = self.context, let item = self.item else {
            return
        }
        let message = item.message
        let file = item.file
        let content = NativeVideoContent(
            id: .message(message.stableId, file.fileId),
            userLocation: .peer(message.id.peerId),
            fileReference: .message(message: MessageReference(message), media: file),
            imageReference: nil,
            streamVideo: .conservative,
            loopVideo: true,
            enableSound: true,
            fetchAutomatically: true,
            placeholderColor: .black,
            storeAfterDownload: nil
        )
        let videoNode = UniversalVideoNode(
            context: context,
            postbox: context.account.postbox,
            audioSession: context.sharedContext.mediaManager.audioSession,
            manager: context.sharedContext.mediaManager.universalVideoManager,
            decoration: GalleryVideoDecoration(),
            content: content,
            priority: .embedded,
            autoplay: true
        )
        videoNode.isUserInteractionEnabled = false
        self.hostNode.addSubnode(videoNode)
        self.videoNode = videoNode

        let bounds = self.contentView.bounds
        if bounds.width > 0.0, bounds.height > 0.0 {
            let layout = self.aspectFitLayout(in: bounds)
            videoNode.frame = layout.frame
            videoNode.updateLayout(size: layout.frame.size, actualSize: layout.actualSize, transition: .immediate)
        }
    }

    func setCurrent(_ isCurrent: Bool) {
        if isCurrent {
            self.attachVideoIfNeeded()
            guard let videoNode = self.videoNode else {
                return
            }
            videoNode.canAttachContent = true
            if self.isUserPaused {
                videoNode.pause()
            } else {
                videoNode.play()
            }
        } else {
            self.isUserPaused = false
            if self.isLowHeatModeEnabled {
                self.detachVideo()
            } else {
                self.attachVideoIfNeeded()
                if let videoNode = self.videoNode {
                    videoNode.pause()
                    videoNode.canAttachContent = false
                }
            }
        }
    }

    func pauseAndDetach() {
        self.isUserPaused = false
        if self.isLowHeatModeEnabled {
            self.detachVideo()
        } else {
            guard let videoNode = self.videoNode else {
                return
            }
            videoNode.pause()
            videoNode.canAttachContent = false
        }
    }

    @discardableResult
    func togglePlayPause() -> Bool {
        guard let videoNode = self.videoNode else {
            return self.isUserPaused
        }
        self.isUserPaused.toggle()
        if self.isUserPaused {
            videoNode.pause()
        } else {
            videoNode.play()
        }
        return self.isUserPaused
    }

    private func detachVideo() {
        if let videoNode = self.videoNode {
            videoNode.pause()
            videoNode.canAttachContent = false
            videoNode.removeFromSupernode()
            self.videoNode = nil
        }
    }

    func clearVideo() {
        self.detachVideo()
        self.context = nil
        self.item = nil
        self.messageId = nil
        self.videoDimensions = nil
        self.isUserPaused = false
    }

    override func prepareForReuse() {
        super.prepareForReuse()
        self.clearVideo()
    }
}
