import AVKit
import CoreMedia
import CoreVideo
import SwiftUI
import UIKit

final class StatusSourceView: UIView {
    override class var layerClass: AnyClass { AVSampleBufferDisplayLayer.self }
    var displayLayer: AVSampleBufferDisplayLayer { layer as! AVSampleBufferDisplayLayer }
}

final class StatusPictureInPicture: NSObject, ObservableObject, AVPictureInPictureControllerDelegate,
    AVPictureInPictureSampleBufferPlaybackDelegate {
    @Published private(set) var isActive = false
    let sourceView = StatusSourceView(frame: CGRect(x: 0, y: 0, width: 160, height: 90))
    private var controller: AVPictureInPictureController?
    private var timer: Timer?
    private var lastText = ""

    override init() {
        super.init()
        sourceView.displayLayer.videoGravity = .resizeAspect
    }

    func start() {
        guard AVPictureInPictureController.isPictureInPictureSupported() else {
            ActivityLog.append("ERROR", message: "Thiết bị không hỗ trợ Picture in Picture")
            return
        }
        guard UserDefaults(suiteName: PrototypeConfig.appGroup)?.bool(forKey: "broadcastActive") == true else {
            ActivityLog.append("ERROR", message: "Bắt đầu broadcast trước khi bật ô trạng thái")
            return
        }
        do {
            try AVAudioSession.sharedInstance().setCategory(.playback, mode: .moviePlayback)
            try AVAudioSession.sharedInstance().setActive(true)
        } catch {
            ActivityLog.append("ERROR", message: "PiP audio session: \(error.localizedDescription)")
            return
        }
        if controller == nil {
            controller = AVPictureInPictureController(contentSource: .init(
                sampleBufferDisplayLayer: sourceView.displayLayer, playbackDelegate: self))
            controller?.delegate = self
        }
        refresh()
        controller?.startPictureInPicture()
    }

    func stop() {
        controller?.stopPictureInPicture()
        timer?.invalidate()
        timer = nil
        isActive = false
    }

    private func refresh() {
        let shared = UserDefaults(suiteName: PrototypeConfig.appGroup)
        shared?.synchronize()
        guard shared?.bool(forKey: "broadcastActive") == true else { stop(); return }
        let phase = shared?.string(forKey: "activityPhase") ?? "paused"
        let text: String
        switch phase {
        case "waiting":
            let nextAt = shared?.double(forKey: "nextAnalysisAt") ?? 0
            text = "\(max(0, Int(ceil(nextAt - Date().timeIntervalSince1970))))s"
        case "sending": text = "↑"
        case "analyzing": text = "◌"
        default: text = "Ⅱ"
        }
        guard text != lastText || sourceView.displayLayer.status == .failed else { return }
        lastText = text
        if sourceView.displayLayer.status == .failed { sourceView.displayLayer.flush() }
        guard let buffer = makeFrame(text) else { return }
        sourceView.displayLayer.enqueue(buffer)
    }

    private func makeFrame(_ text: String) -> CMSampleBuffer? {
        let width = 320, height = 180
        var pixelBuffer: CVPixelBuffer?
        let attributes: [CFString: Any] = [
            kCVPixelBufferCGImageCompatibilityKey: true,
            kCVPixelBufferCGBitmapContextCompatibilityKey: true,
            kCVPixelBufferIOSurfacePropertiesKey: [:]
        ]
        guard CVPixelBufferCreate(kCFAllocatorDefault, width, height, kCVPixelFormatType_32ARGB,
                                  attributes as CFDictionary, &pixelBuffer) == kCVReturnSuccess,
              let pixelBuffer else { return nil }
        CVPixelBufferLockBaseAddress(pixelBuffer, [])
        defer { CVPixelBufferUnlockBaseAddress(pixelBuffer, []) }
        guard let bytes = CVPixelBufferGetBaseAddress(pixelBuffer),
              let context = CGContext(data: bytes, width: width, height: height, bitsPerComponent: 8,
                                      bytesPerRow: CVPixelBufferGetBytesPerRow(pixelBuffer),
                                      space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.noneSkipFirst.rawValue) else { return nil }
        context.setFillColor(UIColor.black.cgColor)
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        let font = UIFont.monospacedDigitSystemFont(ofSize: 92, weight: .semibold)
        let attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: UIColor.white]
        let size = (text as NSString).size(withAttributes: attrs)
        context.translateBy(x: 0, y: CGFloat(height))
        context.scaleBy(x: 1, y: -1)
        UIGraphicsPushContext(context)
        (text as NSString).draw(at: CGPoint(x: (CGFloat(width) - size.width) / 2,
                                            y: (CGFloat(height) - size.height) / 2), withAttributes: attrs)
        UIGraphicsPopContext()
        var format: CMVideoFormatDescription?
        guard CMVideoFormatDescriptionCreateForImageBuffer(allocator: kCFAllocatorDefault,
                                                           imageBuffer: pixelBuffer, formatDescriptionOut: &format) == noErr,
              let format else { return nil }
        var timing = CMSampleTimingInfo(duration: .invalid,
                                        presentationTimeStamp: CMClockGetTime(CMClockGetHostTimeClock()),
                                        decodeTimeStamp: .invalid)
        var sample: CMSampleBuffer?
        guard CMSampleBufferCreateReadyWithImageBuffer(allocator: kCFAllocatorDefault,
                                                        imageBuffer: pixelBuffer, formatDescription: format,
                                                        sampleTiming: &timing, sampleBufferOut: &sample) == noErr,
              let sample else { return nil }
        if let attachments = CMSampleBufferGetSampleAttachmentsArray(sample, createIfNecessary: true) as? [NSMutableDictionary] {
            attachments.first?[kCMSampleAttachmentKey_DisplayImmediately] = true
        }
        return sample
    }

    func pictureInPictureControllerDidStartPictureInPicture(_ pictureInPictureController: AVPictureInPictureController) {
        isActive = true
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in self?.refresh() }
    }

    func pictureInPictureControllerDidStopPictureInPicture(_ pictureInPictureController: AVPictureInPictureController) {
        timer?.invalidate()
        timer = nil
        isActive = false
        lastText = ""
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    func pictureInPictureController(_ pictureInPictureController: AVPictureInPictureController,
                                    failedToStartPictureInPictureWithError error: Error) {
        ActivityLog.append("ERROR", message: "Không bật được ô PiP: \(error.localizedDescription)")
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    func pictureInPictureControllerTimeRangeForPlayback(_ pictureInPictureController: AVPictureInPictureController) -> CMTimeRange {
        CMTimeRange(start: .zero, duration: .positiveInfinity)
    }
    func pictureInPictureControllerIsPlaybackPaused(_ pictureInPictureController: AVPictureInPictureController) -> Bool { false }
    func pictureInPictureController(_ pictureInPictureController: AVPictureInPictureController, setPlaying playing: Bool) {}
    func pictureInPictureController(_ pictureInPictureController: AVPictureInPictureController,
                                    didTransitionToRenderSize newRenderSize: CMVideoDimensions) {}
    func pictureInPictureController(_ pictureInPictureController: AVPictureInPictureController,
                                    skipByInterval skipInterval: CMTime, completion completionHandler: @escaping () -> Void) { completionHandler() }
}

struct StatusPictureInPictureSource: UIViewRepresentable {
    let pictureInPicture: StatusPictureInPicture
    func makeUIView(context: Context) -> UIView { pictureInPicture.sourceView }
    func updateUIView(_ uiView: UIView, context: Context) {}
}
