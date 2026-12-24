import AccountContext
import AlertComponent
import SaveToCameraRoll
import TelegramCore
import TelegramPresentationData

/// Offer the original files only for videos that reached Photos and were rejected.
public func presentSaveToCameraRollError(context: AccountContext, error: SaveToCameraRollError) {
    guard case let .failed(count, total, videos) = error else {
        // DeviceAccess already presents the Settings prompt.
        return
    }
    let presentationData = context.sharedContext.currentPresentationData.with { $0 }
    let strings = presentationData.strings
    var text = total == 1 ? strings.Gallery_SaveFailed : strings.Gallery_SaveBatchFailed("\(count)", "\(total)").string
    let actions: [AlertScreen.Action]
    if videos.isEmpty {
        actions = [.init(title: strings.Common_OK, type: .default)]
    } else {
        if videos.count < count {
            text += "\n\n" + strings.Gallery_SaveFailedVideos
        }
        actions = [
            .init(title: strings.Common_Cancel),
            .init(title: strings.Conversation_SaveToFiles, type: .default, action: {
                let picker = legacyICloudFilePicker(theme: presentationData.theme, mode: .export, urls: videos.map(\.url), completion: { _ in
                    for file in videos {
                        file.release()
                    }
                })
                context.sharedContext.presentGlobalController(picker, nil)
            })
        ]
    }
    context.sharedContext.presentGlobalController(AlertScreen(context: context, text: text, actions: actions), nil)
}
