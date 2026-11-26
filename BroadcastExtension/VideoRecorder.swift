import AVFoundation
import ImageIO
import UIKit

final class VideoRecorder {
    static func makeVideo(from frames: [Data], completion: @escaping (URL?) -> Void) {
        guard let first = frames.first, let size = dimensions(first) else { completion(nil); return }
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".mp4")
        guard let writer = try? AVAssetWriter(outputURL: url, fileType: .mp4) else { completion(nil); return }
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.h264,
            AVVideoWidthKey: size.width, AVVideoHeightKey: size.height,
            AVVideoCompressionPropertiesKey: [AVVideoAverageBitRateKey: 1_000_000]
        ])
        let attributes: [String: Any] = [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
                                         kCVPixelBufferWidthKey as String: size.width,
                                         kCVPixelBufferHeightKey as String: size.height]
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: attributes)
        guard writer.canAdd(input) else { completion(nil); return }
        writer.add(input)
        guard writer.startWriting() else { completion(nil); return }
        writer.startSession(atSourceTime: .zero)
        DispatchQueue.global(qos: .utility).async {
            var valid = true
            for (index, jpeg) in frames.enumerated() {
                guard let image = thumbnail(jpeg, width: size.width, height: size.height),
                      let pool = adaptor.pixelBufferPool else { valid = false; break }
                var pixel: CVPixelBuffer?
                guard CVPixelBufferPoolCreatePixelBuffer(kCFAllocatorDefault, pool, &pixel) == kCVReturnSuccess,
                      let pixel else { valid = false; break }
                CVPixelBufferLockBaseAddress(pixel, [])
                let context = CGContext(data: CVPixelBufferGetBaseAddress(pixel), width: size.width, height: size.height,
                                        bitsPerComponent: 8, bytesPerRow: CVPixelBufferGetBytesPerRow(pixel),
                                        space: CGColorSpaceCreateDeviceRGB(),
                                        bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)
                context?.draw(image, in: CGRect(x: 0, y: 0, width: size.width, height: size.height))
                CVPixelBufferUnlockBaseAddress(pixel, [])
                guard context != nil else { valid = false; break }
                while !input.isReadyForMoreMediaData && writer.status == .writing { Thread.sleep(forTimeInterval: 0.01) }
                guard writer.status == .writing,
                      adaptor.append(pixel, withPresentationTime: CMTime(value: CMTimeValue(index), timescale: CMTimeScale(PrototypeConfig.videoFPS))) else {
                    valid = false; break
                }
            }
            if !valid {
                writer.cancelWriting()
                try? FileManager.default.removeItem(at: url)
                completion(nil)
                return
            }
            input.markAsFinished()
            writer.finishWriting {
                if writer.status == .completed { completion(url) }
                else { try? FileManager.default.removeItem(at: url); completion(nil) }
            }
        }
    }

    private static func dimensions(_ data: Data) -> (width: Int, height: Int)? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = properties[kCGImagePropertyPixelWidth] as? Int,
              let height = properties[kCGImagePropertyPixelHeight] as? Int,
              width > 0, height > 0 else { return nil }
        let scale = PrototypeConfig.scaleHeight.map { min(1.0, Double($0) / Double(height)) } ?? 1.0
        return (max(2, Int(Double(width) * scale) & ~1), max(2, Int(Double(height) * scale) & ~1))
    }

    private static func thumbnail(_ data: Data, width: Int, height: Int) -> CGImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        return CGImageSourceCreateThumbnailAtIndex(source, 0, [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: max(width, height)
        ] as CFDictionary)
    }
}
