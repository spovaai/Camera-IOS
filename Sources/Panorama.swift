import Foundation
import CoreMotion
import CoreImage
import CoreGraphics
import CoreVideo
import UIKit

/// Panorama berbasis giroskop: sudut putar menentukan posisi tiap irisan tengah bingkai.
/// Tanpa pencocokan fitur, jadi tidak bisa "tersesat"; cukup geser stabil dan datar.
final class PanoStitcher {
    private let motion: CMMotionManager
    private let motionQueue = OperationQueue()
    private let lock = NSLock()
    private let ci: CIContext

    private var canvas: CGContext?
    private var canvasW = 0
    private var canvasH = 0
    private var frameW = 0
    private var frameH = 0
    private var focal: Double = 1000
    private var angle: Double = 0          // radian yang sudah disapu (positif searah arah sapuan)
    private var lastAngle: Double = 0
    private var lastX = 0                  // posisi tengah terakhir di kanvas (koordinat urutan sapuan)
    private var lastTime: TimeInterval = 0
    private var rightward = true
    private var maxAngle: Double = 4.5     // sekitar 258 derajat
    private(set) var active = false
    private var lastPreview: Date = .distantPast
    private var firstDrawn = false
    private var lastCGFrame: CGImage?

    /// (progres 0...1, gambar pratinjau kecil)
    var onUpdate: ((Double, UIImage?) -> Void)?
    var onAutoStop: (() -> Void)?

    init(context: CIContext, motion: CMMotionManager) {
        self.ci = context
        self.motion = motion
        motionQueue.maxConcurrentOperationCount = 1
    }

    func start(frameWidth: Int, frameHeight: Int, fovDegrees: Float, rightward: Bool) -> Bool {
        guard motion.isDeviceMotionAvailable else { return false }
        lock.lock()
        frameW = frameWidth
        frameH = frameHeight
        let fov = Double(max(fovDegrees, 30)) * Double.pi / 180
        focal = Double(max(frameWidth, frameHeight)) / 2 / tan(fov / 2)
        self.rightward = rightward
        canvasW = min(Int(focal * maxAngle) + frameWidth * 2, 14000)
        canvasH = frameHeight
        let cs = CGColorSpaceCreateDeviceRGB()
        canvas = CGContext(data: nil, width: canvasW, height: canvasH, bitsPerComponent: 8, bytesPerRow: 0,
                           space: cs, bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)
        canvas?.setFillColor(UIColor.black.cgColor)
        canvas?.fill(CGRect(x: 0, y: 0, width: canvasW, height: canvasH))
        angle = 0
        lastAngle = 0
        lastX = frameWidth / 2
        lastTime = 0
        firstDrawn = false
        active = true
        lock.unlock()

        motion.deviceMotionUpdateInterval = 1.0 / 60.0
        motion.startDeviceMotionUpdates(using: .xArbitraryZVertical, to: motionQueue) { [weak self] dm, _ in
            guard let self = self, let dm = dm else { return }
            let t = dm.timestamp
            self.lock.lock()
            if self.lastTime > 0 {
                let dt = t - self.lastTime
                let w = dm.rotationRate
                let g = dm.gravity
                let dot = w.x * g.x + w.y * g.y + w.z * g.z   // laju putar terhadap sumbu gravitasi
                let rate = self.rightward ? dot : -dot
                self.angle += rate * dt
                if self.angle < 0 { self.angle = 0 }
            }
            self.lastTime = t
            self.lock.unlock()
        }
        return true
    }

    private func cx(_ a: Double) -> Int {
        let off = Int(focal * a)
        return rightward ? frameW / 2 + off : canvasW - frameW / 2 - off
    }

    /// Dipanggil untuk setiap bingkai kamera (potret, BGRA).
    func feed(_ pb: CVPixelBuffer) {
        lock.lock()
        guard active, let ctx = canvas else { lock.unlock(); return }
        let a = angle
        let w = CVPixelBufferGetWidth(pb)
        let h = CVPixelBufferGetHeight(pb)
        let fw = frameW
        lock.unlock()
        guard w == fw else { return }

        let full = CIImage(cvPixelBuffer: pb)

        if !firstDrawn {
            if let cg = ci.createCGImage(full, from: full.extent) {
                let x = rightward ? 0 : canvasW - fw
                ctx.draw(cg, in: CGRect(x: x, y: 0, width: fw, height: min(h, canvasH)))
                firstDrawn = true
                lastX = cx(0)
                lastAngle = 0
            }
            return
        }

        let prevX = lastX
        let curX = cx(a)
        let d = abs(curX - prevX)
        let ahead = rightward ? (curX > prevX) : (curX < prevX)
        if d >= 3 && ahead && d < fw / 2 {
            let srcX = rightward ? fw / 2 - d : fw / 2
            let strip = full.cropped(to: CGRect(x: srcX, y: 0, width: d, height: h))
            if let cg = ci.createCGImage(strip, from: strip.extent) {
                let destX = min(prevX, curX)
                ctx.draw(cg, in: CGRect(x: destX, y: 0, width: d, height: min(h, canvasH)))
                lastX = curX
                lastAngle = a
                lastCGFrame = nil
            }
        } else if d >= fw / 2 {
            // Gerak terlalu cepat: berhenti agar tidak ada lubang di hasil
            DispatchQueue.main.async { [weak self] in self?.onAutoStop?() }
            return
        }

        let progress = min(1, a / maxAngle)
        if Date().timeIntervalSince(lastPreview) > 0.3 {
            lastPreview = Date()
            let img = previewImage()
            DispatchQueue.main.async { [weak self] in self?.onUpdate?(progress, img) }
        }
        if a >= maxAngle {
            DispatchQueue.main.async { [weak self] in self?.onAutoStop?() }
        }
    }

    private func previewImage() -> UIImage? {
        guard let ctx = canvas, let full = ctx.makeImage() else { return nil }
        let lo: Int
        let hi: Int
        if rightward {
            lo = 0
            hi = min(canvasW, lastX + frameW / 2)
        } else {
            lo = max(0, lastX - frameW / 2)
            hi = canvasW
        }
        guard hi - lo > 8, let crop = full.cropping(to: CGRect(x: lo, y: 0, width: hi - lo, height: canvasH)) else { return nil }
        let scale = 120.0 / CGFloat(canvasH)
        let size = CGSize(width: CGFloat(hi - lo) * scale, height: 120)
        let r = UIGraphicsImageRenderer(size: size)
        return r.image { _ in UIImage(cgImage: crop).draw(in: CGRect(origin: .zero, size: size)) }
    }

    /// Selesaikan dan kembalikan gambar akhir (nil jika sapuan terlalu pendek).
    func finish(lastFrame: CVPixelBuffer?) -> UIImage? {
        motion.stopDeviceMotionUpdates()
        lock.lock()
        defer { lock.unlock() }
        guard active, let ctx = canvas else { active = false; return nil }
        active = false
        if angle < 0.17 { canvas = nil; return nil }   // kurang dari sekitar 10 derajat

        if let pb = lastFrame {
            let full = CIImage(cvPixelBuffer: pb)
            let h = CVPixelBufferGetHeight(pb)
            let half: CGRect = rightward
                ? CGRect(x: frameW / 2, y: 0, width: frameW / 2, height: h)
                : CGRect(x: 0, y: 0, width: frameW / 2, height: h)
            let strip = full.cropped(to: half)
            if let cg = ci.createCGImage(strip, from: strip.extent) {
                let x = rightward ? lastX : lastX - frameW / 2
                ctx.draw(cg, in: CGRect(x: x, y: 0, width: frameW / 2, height: min(h, canvasH)))
            }
        }
        let lo: Int
        let hi: Int
        if rightward {
            lo = 0
            hi = min(canvasW, lastX + frameW / 2)
        } else {
            lo = max(0, lastX - frameW / 2)
            hi = canvasW
        }
        guard hi - lo > 16, let full = ctx.makeImage(),
              let crop = full.cropping(to: CGRect(x: lo, y: 0, width: hi - lo, height: canvasH)) else {
            canvas = nil
            return nil
        }
        canvas = nil
        return UIImage(cgImage: crop)
    }

    func cancel() {
        motion.stopDeviceMotionUpdates()
        lock.lock()
        active = false
        canvas = nil
        lock.unlock()
    }
}
