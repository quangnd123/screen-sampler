import CoreMedia
import CoreImage
import UIKit

final class FrameEncoder {
    private let context = CIContext(options: [.cacheIntermediates: false])

    func encodeJPEG(from sampleBuffer: CMSampleBuffer) -> Data? {
        guard let buffer = CMSampleBufferGetImageBuffer(sampleBuffer) else { return nil }
        let image = CIImage(cvPixelBuffer: buffer)
        guard let cgImage = context.createCGImage(image, from: image.extent) else { return nil }
        return UIImage(cgImage: cgImage).jpegData(compressionQuality: PrototypeConfig.jpegQuality)
    }
}
