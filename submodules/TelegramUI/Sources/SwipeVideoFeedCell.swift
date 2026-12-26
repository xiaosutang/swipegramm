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
    private var messageId: MessageId?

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
            videoNode.frame = CGRect(origin: CGPoint(), size: bounds.size)
            videoNode.updateLayout(size: bounds.size, actualSize: bounds.size, transition: .immediate)
        }
    }

    func configure(context: AccountContext, item: SwipeVideoItem, isCurrent: Bool) {
        if self.messageId == item.messageId, self.videoNode != nil {
            self.setCurrent(isCurrent)
            return
        }
        self.clearVideo()
        self.messageId = item.messageId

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
            videoNode.frame = CGRect(origin: CGPoint(), size: bounds.size)
            videoNode.updateLayout(size: bounds.size, actualSize: bounds.size, transition: .immediate)
        }
        self.setCurrent(isCurrent)
    }

    func setCurrent(_ isCurrent: Bool) {
        guard let videoNode = self.videoNode else {
            return
        }
        if isCurrent {
            videoNode.canAttachContent = true
            videoNode.play()
        } else {
            videoNode.pause()
            videoNode.canAttachContent = false
        }
    }

    func pauseAndDetach() {
        guard let videoNode = self.videoNode else {
            return
        }
        videoNode.pause()
        videoNode.canAttachContent = false
    }

    func togglePlayPause() {
        self.videoNode?.togglePlayPause()
    }

    func clearVideo() {
        if let videoNode = self.videoNode {
            videoNode.pause()
            videoNode.canAttachContent = false
            videoNode.removeFromSupernode()
            self.videoNode = nil
        }
        self.messageId = nil
    }

    override func prepareForReuse() {
        super.prepareForReuse()
        self.clearVideo()
    }
}
