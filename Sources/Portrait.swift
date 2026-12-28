import Foundation
import CoreImage
import Vision
import UIKit

/// Efek Potret berbasis segmentasi orang (Vision). Bekerja di semua kamera, termasuk iPhone 12.
enum PortraitProcessor {
    /// aperture: nilai f (1.4 ... 16). Makin kecil makin blur.
    static func process(_ image: CIImage, aperture: Float, lighting: LightingFX, context: CIContext) -> CIImage? {
        guard let mask = personMask(for: image, context: context) else { return nil }

        let extent = image.extent
        let sigma = Double(extent.width) * 0.011 * Double(max(0.15, (16.0 - aperture) / 14.6))
        let blurred = image.clampedToExtent()
            .applyingFilter("CIGaussianBlur", parameters: [kCIInputRadiusKey: sigma])
            .cropped(to: extent)

        var subject = image
        var background = blurred

        switch lighting {
        case .natural:
            break
        case .studio:
            subject = subject.applyingFilter("CIColorControls", parameters: [kCIInputBrightnessKey: 0.07, kCIInputContrastKey: 1.06])
        case .contour:
            subject = subject
                .applyingFilter("CIColorControls", parameters: [kCIInputContrastKey: 1.22, kCIInputBrightnessKey: -0.02])
                .applyingFilter("CIHighlightShadowAdjust", parameters: ["inputShadowAmount": -0.35, "inputHighlightAmount": 0.9])
        case .stage:
            background = CIImage(color: CIColor(red: 0, green: 0, blue: 0)).cropped(to: extent)
            subject = subject.applyingFilter("CIColorControls", parameters: [kCIInputContrastKey: 1.1, kCIInputBrightnessKey: 0.03])
        case .stageMono:
            background = CIImage(color: CIColor(red: 0, green: 0, blue: 0)).cropped(to: extent)
            subject = subject.applyingFilter("CIColorControls", parameters: [kCIInputSaturationKey: 0.0, kCIInputContrastKey: 1.15])
        case .highKeyMono:
            background = CIImage(color: CIColor(red: 1, green: 1, blue: 1)).cropped(to: extent)
            subject = subject.applyingFilter("CIColorControls", parameters: [kCIInputSaturationKey: 0.0, kCIInputBrightnessKey: 0.1, kCIInputContrastKey: 0.95])
        }

        let out = subject.applyingFilter("CIBlendWithMask", parameters: [
            kCIInputBackgroundImageKey: background,
            kCIInputMaskImageKey: mask
        ])
        return out.cropped(to: extent)
    }

    private static func personMask(for image: CIImage, context: CIContext) -> CIImage? {
        let request = VNGeneratePersonSegmentationRequest()
        request.qualityLevel = .accurate
        request.outputPixelFormat = kCVPixelFormatType_OneComponent8
        let handler = VNImageRequestHandler(ciImage: image, options: [:])
        do { try handler.perform([request]) } catch { return nil }
        guard let obs = request.results?.first as? VNPixelBufferObservation else { return nil }
        var mask = CIImage(cvPixelBuffer: obs.pixelBuffer)

        // Tolak jika hampir tidak ada orang di bingkai
        let avg = mask.applyingFilter("CIAreaAverage", parameters: [kCIInputExtentKey: CIVector(cgRect: mask.extent)])
        var px = [UInt8](repeating: 0, count: 4)
        context.render(avg, toBitmap: &px, rowBytes: 4, bounds: CGRect(x: 0, y: 0, width: 1, height: 1), format: .RGBA8, colorSpace: nil)
        if px[0] < 6 { return nil }

        let sx = image.extent.width / mask.extent.width
        let sy = image.extent.height / mask.extent.height
        mask = mask.transformed(by: CGAffineTransform(scaleX: sx, y: sy))
        mask = mask.clampedToExtent()
            .applyingFilter("CIGaussianBlur", parameters: [kCIInputRadiusKey: 2.0])
            .cropped(to: image.extent)
        return mask
    }
}
