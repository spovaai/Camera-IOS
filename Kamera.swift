import SwiftUI
import AVFoundation
import Photos
import MetalKit
import Vision
import CoreMotion
import CoreImage.CIFilterBuiltins

@main
struct KameraApp: App {
    var body: some Scene { WindowGroup { ContentView().preferredColorScheme(.dark) } }
}

// MARK: - Model

enum Mode: String, CaseIterable {
    case timelapse = "SELANG WAKTU", slomo = "SLO-MO", video = "VIDEO"
    case photo = "FOTO", portrait = "POTRET", pano = "PANO"
    var isVideo: Bool { self == .timelapse || self == .slomo || self == .video }
}

struct Style {
    var preset = 0
    var tone: Double = 0      // -100...100
    var color: Double = 0     // -100...100
    var palette: Double = 100 // 0...100
    var texture: Double = 0   // -100...100
    var grain: Double = 0     // 0...100

    // nama, hangat, tint, saturasi, kontras, terang
    static let presets: [(String, Double, Double, Double, Double, Double)] = [
        ("STANDAR", 0, 0, 1, 1, 0),
        ("AMBER", 1400, 0, 1.08, 1.04, 0),
        ("GOLD", 900, -8, 1.12, 1.02, 0.01),
        ("ROSE GOLD", 600, 22, 1.02, 1.0, 0.02),
        ("NETRAL", 0, 0, 0.92, 0.96, 0.01),
        ("COOL ROSE", -900, 20, 1.0, 1.02, 0),
        ("BRIGHT", 0, 0, 1.18, 1.0, 0.07),
        ("DRAMATIC", -200, 0, 0.9, 1.22, -0.03),
        ("PEARL", 200, 6, 0.95, 0.9, 0.08),
        ("MONO", 0, 0, 0, 1.1, 0)
    ]

    func apply(_ input: CIImage) -> CIImage {
        let p = Style.presets[preset]
        let k = palette / 100
        var img = input
        let warm = p.1 * k
        let tint = p.2 * k
        if warm != 0 || tint != 0 {
            let f = CIFilter.temperatureAndTint()
            f.inputImage = img
            f.neutral = CIVector(x: CGFloat(6500 + warm), y: CGFloat(tint))
            f.targetNeutral = CIVector(x: 6500, y: 0)
            img = f.outputImage ?? img
        }
        let sat = max(0, (1 + (p.3 - 1) * k) * (1 + color / 100 * 0.8))
        let con = 1 + (p.4 - 1) * k
        let bri = p.5 * k
        if sat != 1 || con != 1 || bri != 0 {
            let f = CIFilter.colorControls()
            f.inputImage = img
            f.saturation = Float(sat)
            f.contrast = Float(con)
            f.brightness = Float(bri)
            img = f.outputImage ?? img
        }
        if tone != 0 {
            let f = CIFilter.gammaAdjust()
            f.inputImage = img
            f.power = Float(pow(2, -tone / 100 * 0.7))
            img = f.outputImage ?? img
        }
        if texture > 0 {
            let f = CIFilter.unsharpMask()
            f.inputImage = img.clampedToExtent()
            f.radius = 2.5
            f.intensity = Float(texture / 100 * 1.2)
            img = f.outputImage ?? img
        } else if texture < 0 {
            img = img.clampedToExtent().applyingGaussianBlur(sigma: -texture / 100 * 2)
        }
        img = img.cropped(to: input.extent)
        if grain > 0, let noise = CIFilter.randomGenerator().outputImage {
            let shift = CGAffineTransform(translationX: CGFloat.random(in: -500...0), y: CGFloat.random(in: -500...0))
            let a = CGFloat(grain / 100 * 0.35)
            let mono = noise.transformed(by: shift).applyingFilter("CIColorMatrix", parameters: [
                "inputRVector": CIVector(x: 0, y: 1, z: 0, w: 0),
                "inputGVector": CIVector(x: 0, y: 1, z: 0, w: 0),
                "inputBVector": CIVector(x: 0, y: 1, z: 0, w: 0),
                "inputAVector": CIVector(x: 0, y: 0, z: 0, w: 0),
                "inputBiasVector": CIVector(x: 0, y: 0, z: 0, w: a)
            ]).cropped(to: input.extent)
            img = mono.applyingFilter("CISoftLightBlendMode",
                                      parameters: [kCIInputBackgroundImageKey: img]).cropped(to: input.extent)
        }
        return img
    }
}

enum LUT {
    static let names = ["TANPA LOOK", "TEAL ORANGE", "FILM HANGAT", "BLEACH", "NOIR"]

    static func cube(_ fn: (Float, Float, Float) -> (Float, Float, Float)) -> Data {
        let n = 32
        var d: [Float] = []
        d.reserveCapacity(n * n * n * 4)
        for b in 0..<n {
            for g in 0..<n {
                for r in 0..<n {
                    let o = fn(Float(r) / 31, Float(g) / 31, Float(b) / 31)
                    d += [min(max(o.0, 0), 1), min(max(o.1, 0), 1), min(max(o.2, 0), 1), 1]
                }
            }
        }
        return d.withUnsafeBufferPointer { Data(buffer: $0) }
    }

    static func luma(_ r: Float, _ g: Float, _ b: Float) -> Float { 0.2126 * r + 0.7152 * g + 0.0722 * b }
    static func sCurve(_ x: Float) -> Float { x * x * (3 - 2 * x) }
    static func mix(_ a: Float, _ b: Float, _ t: Float) -> Float { a + (b - a) * t }

    static let log: Data = cube { r, g, b in
        func enc(_ v: Float) -> Float {
            let lin: Float = v <= 0.04045 ? v / 12.92 : powf((v + 0.055) / 1.055, 2.4)
            return 0.09 + 0.75 * log2f(1 + 40 * lin) / log2f(41)
        }
        let x = enc(r), y = enc(g), z = enc(b)
        let l = luma(x, y, z)
        return (mix(l, x, 0.85), mix(l, y, 0.85), mix(l, z, 0.85))
    }

    static let looks: [Data] = [
        cube { r, g, b in // teal orange
            let l = luma(r, g, b)
            let t = sCurve(l)
            return (mix(r, sCurve(r), 0.5) + (t - 0.4) * 0.12, mix(g, sCurve(g), 0.5),
                    mix(b, sCurve(b), 0.5) - (t - 0.5) * 0.14)
        },
        cube { r, g, b in // film hangat
            (0.04 + r * 0.95 + 0.02, 0.04 + g * 0.92, 0.05 + b * 0.84)
        },
        cube { r, g, b in // bleach
            let l = luma(r, g, b)
            return (sCurve(mix(l, r, 0.5)), sCurve(mix(l, g, 0.5)), sCurve(mix(l, b, 0.5)))
        },
        cube { r, g, b in // noir
            let l = sCurve(luma(r, g, b))
            return (l, l, l)
        }
    ]

    static let falseColor: Data = cube { r, g, b in
        let l = luma(r, g, b)
        if l < 0.03 { return (0.5, 0, 0.8) }
        if l < 0.15 { return (0, 0.2, 1) }
        if l > 0.97 { return (1, 0, 0) }
        if l > 0.9 { return (1, 0.9, 0) }
        if l > 0.4 && l < 0.48 { return (0, 0.8, 0.2) }
        if l > 0.52 && l < 0.6 { return (1, 0.5, 0.7) }
        return (l, l, l)
    }

    static func apply(_ data: Data, to img: CIImage) -> CIImage {
        let f = CIFilter.colorCubeWithColorSpace()
        f.inputImage = img
        f.cubeDimension = 32
        f.cubeData = data
        f.colorSpace = CGColorSpace(name: CGColorSpace.sRGB)!
        return f.outputImage?.cropped(to: img.extent) ?? img
    }
}

// warna akhir yang ikut disimpan
func grade(_ img: CIImage, _ cfg: Config) -> CIImage {
    var out = cfg.style.apply(img)
    if cfg.log && cfg.mode.isVideo { out = LUT.apply(LUT.log, to: out) }
    else if cfg.look > 0 { out = LUT.apply(LUT.looks[cfg.look - 1], to: out) }
    return out
}

// alat bantu, hanya tampil di layar
func monitor(_ img: CIImage, _ cfg: Config) -> CIImage {
    var out = img
    if cfg.log && cfg.mode.isVideo && cfg.lutPreview && cfg.look > 0 {
        out = LUT.apply(LUT.looks[cfg.look - 1], to: cfg.style.apply(cfg.source ?? img))
    }
    if cfg.falseColor { return LUT.apply(LUT.falseColor, to: cfg.source ?? img) }
    let source = cfg.source ?? img
    if cfg.zebra {
        let th = CIFilter.colorThreshold()
        th.inputImage = source
        th.threshold = 0.88
        let st = CIFilter.stripesGenerator()
        st.color0 = CIColor.black
        st.color1 = CIColor.white
        st.width = Float(img.extent.width / 120)
        if let mask = th.outputImage, let stripes = st.outputImage {
            let rotated = stripes.transformed(by: CGAffineTransform(rotationAngle: .pi / 4)).cropped(to: img.extent)
            let both = rotated.applyingFilter("CIMultiplyCompositing", parameters: [kCIInputBackgroundImageKey: mask])
            out = CIImage(color: CIColor.black).cropped(to: img.extent)
                .applyingFilter("CIBlendWithRedMask", parameters: [kCIInputBackgroundImageKey: out, kCIInputMaskImageKey: both])
        }
    }
    if cfg.peaking {
        let e = CIFilter.edges()
        e.inputImage = source
        e.intensity = 6
        let th = CIFilter.colorThreshold()
        th.inputImage = e.outputImage?.applyingFilter("CIColorControls", parameters: [kCIInputSaturationKey: 0])
        th.threshold = 0.25
        if let mask = th.outputImage {
            out = CIImage(color: CIColor.red).cropped(to: img.extent)
                .applyingFilter("CIBlendWithRedMask", parameters: [kCIInputBackgroundImageKey: out, kCIInputMaskImageKey: mask])
        }
    }
    return out.cropped(to: img.extent)
}

let shutterSpeeds: [Int32] = [24, 30, 48, 50, 60, 120, 250, 500, 1000, 2000]

struct ProSettings {
    var manual = false
    var shutter = 2 // indeks shutterSpeeds
    var iso: Double = 100
    var lockWB = false
    var kelvin: Double = 5500
    var manualFocus = false
    var focus: Double = 0.7
}

struct Config {
    var mode: Mode = .photo
    var style = Style()
    var aspect = 0 // 0 = 4:3, 1 = 1:1, 2 = 16:9
    var front = false
    var log = false
    var look = 0
    var lutPreview = true
    var zebra = false
    var peaking = false
    var falseColor = false
    var histogram = false
    var source: CIImage? = nil
}

// MARK: - Helper gambar

let gpu = CIContext()

func crop(_ img: CIImage, aspect: Int) -> CIImage {
    let ratio: CGFloat = [4.0 / 3.0, 1.0, 16.0 / 9.0][aspect] // tinggi / lebar
    let e = img.extent
    var w = e.width, h = e.width * ratio
    if h > e.height { h = e.height; w = h / ratio }
    let r = CGRect(x: e.midX - w / 2, y: e.midY - h / 2, width: w, height: h).integral
    return normalize(img.cropped(to: r))
}

func normalize(_ img: CIImage) -> CIImage {
    img.transformed(by: CGAffineTransform(translationX: -img.extent.minX, y: -img.extent.minY))
}

func portraitBlur(_ img: CIImage, fast: Bool) -> CIImage {
    let req = VNGeneratePersonSegmentationRequest()
    req.qualityLevel = fast ? .fast : .accurate
    req.outputPixelFormat = kCVPixelFormatType_OneComponent8
    try? VNImageRequestHandler(ciImage: img, options: [:]).perform([req])
    guard let buf = req.results?.first?.pixelBuffer else { return img }
    var mask = CIImage(cvPixelBuffer: buf)
    mask = mask.transformed(by: CGAffineTransform(scaleX: img.extent.width / mask.extent.width,
                                                  y: img.extent.height / mask.extent.height))
    let blurred = img.clampedToExtent()
        .applyingGaussianBlur(sigma: Double(img.extent.width) / 90)
        .cropped(to: img.extent)
    let f = CIFilter.blendWithRedMask()
    f.inputImage = img
    f.backgroundImage = blurred
    f.maskImage = mask
    return f.outputImage ?? img
}

// MARK: - Preview Metal

final class MetalPreview: MTKView, MTKViewDelegate {
    let queue: MTLCommandQueue
    let ci: CIContext
    var image: CIImage?

    init() {
        let dev = MTLCreateSystemDefaultDevice()!
        queue = dev.makeCommandQueue()!
        ci = CIContext(mtlDevice: dev)
        super.init(frame: .zero, device: dev)
        framebufferOnly = false
        isPaused = true
        enableSetNeedsDisplay = false
        delegate = self
    }
    required init(coder: NSCoder) { fatalError() }
    func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {}

    func draw(in view: MTKView) {
        guard let img = image, let drawable = currentDrawable,
              let cmd = queue.makeCommandBuffer() else { return }
        let size = drawableSize
        let s = min(size.width / img.extent.width, size.height / img.extent.height)
        var out = img.transformed(by: CGAffineTransform(scaleX: s, y: s))
        out = out.transformed(by: CGAffineTransform(translationX: (size.width - out.extent.width) / 2,
                                                    y: (size.height - out.extent.height) / 2))
        let bg = CIImage(color: .black).cropped(to: CGRect(origin: .zero, size: size))
        ci.render(out.composited(over: bg), to: drawable.texture, commandBuffer: cmd,
                  bounds: bg.extent, colorSpace: CGColorSpaceCreateDeviceRGB())
        cmd.present(drawable)
        cmd.commit()
    }
}

struct PreviewView: UIViewRepresentable {
    let view: MetalPreview
    func makeUIView(context: Context) -> MetalPreview { view }
    func updateUIView(_ uiView: MetalPreview, context: Context) {}
}

// MARK: - Delegate foto

final class PhotoJob: NSObject, AVCapturePhotoCaptureDelegate {
    var photo: Data?
    var movie: URL?
    let done: (Data?, URL?) -> Void
    init(done: @escaping (Data?, URL?) -> Void) { self.done = done }

    func photoOutput(_ output: AVCapturePhotoOutput, didFinishProcessingPhoto p: AVCapturePhoto, error: Error?) {
        if error == nil { photo = p.fileDataRepresentation() }
    }
    func photoOutput(_ output: AVCapturePhotoOutput, didFinishProcessingLivePhotoToMovieFileAt url: URL,
                     duration: CMTime, photoDisplayTime: CMTime,
                     resolvedSettings: AVCaptureResolvedPhotoSettings, error: Error?) {
        if error == nil { movie = url }
    }
    func photoOutput(_ output: AVCapturePhotoOutput, didFinishCaptureFor r: AVCaptureResolvedPhotoSettings, error: Error?) {
        done(photo, movie)
    }
}

// MARK: - Kamera

final class Camera: NSObject, ObservableObject,
                    AVCaptureVideoDataOutputSampleBufferDelegate, AVCaptureAudioDataOutputSampleBufferDelegate {
    @Published var mode: Mode = .photo { didSet { sync(); reconfigure() } }
    @Published var style = Style() { didSet { sync() } }
    @Published var aspect = 0 { didSet { sync() } }
    @Published var front = false { didSet { sync(); reconfigure() } }
    @Published var flash = false { didSet { updateTorch() } }
    @Published var live = false
    @Published var night = false
    @Published var hdr = true
    @Published var timerSec = 0
    @Published var ev: Double = 0 { didSet { applyEV() } }
    @Published var zoom: Double = 1
    @Published var recording = false
    @Published var countdown = 0
    @Published var elapsed = 0
    @Published var message = ""
    @Published var res4K = false { didSet { reconfigure() } }
    @Published var fps: Int32 = 30 { didSet { reconfigure() } }
    @Published var stabil = true { didSet { reconfigure() } }
    @Published var mirrorFront = true { didSet { reconfigure() } }
    @Published var usePro = false { didSet { reconfigure() } }
    @Published var pro = ProSettings() { didSet { applyPro() } }
    @Published var log = false { didSet { sync() } }
    @Published var look = 0 { didSet { sync() } }
    @Published var lutPreview = true { didSet { sync() } }
    @Published var zebra = false { didSet { sync() } }
    @Published var peaking = false { didSet { sync() } }
    @Published var falseColor = false { didSet { sync() } }
    @Published var histogramOn = false { didSet { sync() } }
    @Published var histogram: [CGFloat] = []
    @Published var levelOn = false { didSet { updateLevel() } }
    @Published var roll: Double = 0
    @Published var guide = false
    @Published var audioLevel: Double = 0
    @Published var locked = false
    @Published var qr = ""
    private let metaOut = AVCaptureMetadataOutput()
    private let levelMotion = CMMotionManager()
    private var bursting = false

    let preview = MetalPreview()
    private let session = AVCaptureSession()
    private let photoOut = AVCapturePhotoOutput()
    private let videoOut = AVCaptureVideoDataOutput()
    private let audioOut = AVCaptureAudioDataOutput()
    private let sessionQ = DispatchQueue(label: "session")
    private let dataQ = DispatchQueue(label: "data")
    private var device: AVCaptureDevice?
    private var jobs: [Int64: PhotoJob] = [:]
    private var clock: Timer?

    private let lock = NSLock()
    private var shared = Config()
    private func sync() {
        var c = Config(mode: mode, style: style, aspect: aspect, front: front)
        c.log = log; c.look = look; c.lutPreview = lutPreview
        c.zebra = zebra; c.peaking = peaking; c.falseColor = falseColor; c.histogram = histogramOn
        lock.lock(); shared = c; lock.unlock()
    }
    private func current() -> Config { lock.lock(); defer { lock.unlock() }; return shared }

    // hanya dipakai di dataQ
    private var writer: AVAssetWriter?
    private var vIn: AVAssetWriterInput?
    private var aIn: AVAssetWriterInput?
    private var adaptor: AVAssetWriterInputPixelBufferAdaptor?
    private var wantRecord = false
    private var recMode: Mode = .video
    private var startTime = CMTime.zero
    private var lastLapse = CMTime.zero
    private var lapseCount = 0
    private var frameCount = 0

    // pano
    private let motion = CMMotionManager()
    private var panoOn = false
    private var panoStrips: [CIImage] = []
    private var panoTime: TimeInterval?
    private var panoStep: Double = 0
    private var panoAngle: Double = 0
    private var fov: Double = 65

    func start() {
        AVCaptureDevice.requestAccess(for: .video) { ok in
            guard ok else { self.say("Izinkan akses kamera di Pengaturan"); return }
            AVCaptureDevice.requestAccess(for: .audio) { _ in
                PHPhotoLibrary.requestAuthorization(for: .addOnly) { _ in
                    DispatchQueue.main.async { self.reconfigure() }
                }
            }
        }
    }

    func say(_ text: String) {
        DispatchQueue.main.async {
            self.message = text
            DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) {
                if self.message == text { self.message = "" }
            }
        }
    }

    func reconfigure() {
        if recording { return }
        sync()
        let m = mode, isFront = front
        let want4K = res4K, rate = fps, manual = usePro, stab = stabil, mirror = mirrorFront
        zoom = 1
        locked = false
        sessionQ.async {
            let s = self.session
            s.beginConfiguration()
            s.inputs.forEach { s.removeInput($0) }
            s.outputs.forEach { s.removeOutput($0) }
            s.sessionPreset = m.isVideo ? .hd1920x1080 : .photo

            var cam: AVCaptureDevice?
            if isFront {
                cam = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .front)
            } else if m != .slomo && m != .pano && !manual {
                cam = AVCaptureDevice.default(.builtInDualWideCamera, for: .video, position: .back)
            }
            if cam == nil {
                cam = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back)
            }
            guard let d = cam, let input = try? AVCaptureDeviceInput(device: d), s.canAddInput(input) else {
                s.commitConfiguration(); return
            }
            s.addInput(input)
            self.device = d
            if let mic = AVCaptureDevice.default(for: .audio),
               let a = try? AVCaptureDeviceInput(device: mic), s.canAddInput(a) {
                s.addInput(a)
            }

            self.videoOut.videoSettings = [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA]
            self.videoOut.alwaysDiscardsLateVideoFrames = true
            self.videoOut.setSampleBufferDelegate(self, queue: self.dataQ)
            if s.canAddOutput(self.videoOut) { s.addOutput(self.videoOut) }
            if m.isVideo {
                self.audioOut.setSampleBufferDelegate(self, queue: self.dataQ)
                if s.canAddOutput(self.audioOut) { s.addOutput(self.audioOut) }
            } else if s.canAddOutput(self.photoOut) {
                s.addOutput(self.photoOut)
                self.photoOut.maxPhotoQualityPrioritization = .quality
                self.photoOut.isLivePhotoCaptureEnabled = self.photoOut.isLivePhotoCaptureSupported
            }

            if m == .slomo {
                let f = d.formats.first { f in
                    let dim = CMVideoFormatDescriptionGetDimensions(f.formatDescription)
                    return dim.width == 1920 && dim.height == 1080 &&
                        f.videoSupportedFrameRateRanges.contains { $0.maxFrameRate >= 120 }
                }
                if let f = f, (try? d.lockForConfiguration()) != nil {
                    d.activeFormat = f
                    d.activeVideoMinFrameDuration = CMTime(value: 1, timescale: 120)
                    d.activeVideoMaxFrameDuration = CMTime(value: 1, timescale: 120)
                    d.unlockForConfiguration()
                } else {
                    self.say("Slo-mo tidak didukung kamera ini")
                }
            } else if m.isVideo {
                let w: Int32 = want4K ? 3840 : 1920
                let h: Int32 = want4K ? 2160 : 1080
                let f = d.formats.first { f in
                    let dim = CMVideoFormatDescriptionGetDimensions(f.formatDescription)
                    return dim.width == w && dim.height == h &&
                        CMFormatDescriptionGetMediaSubType(f.formatDescription) == kCVPixelFormatType_420YpCbCr8BiPlanarFullRange &&
                        f.videoSupportedFrameRateRanges.contains { $0.maxFrameRate >= Double(rate) }
                }
                if let f = f, (try? d.lockForConfiguration()) != nil {
                    d.activeFormat = f
                    d.activeVideoMinFrameDuration = CMTime(value: 1, timescale: rate)
                    d.activeVideoMaxFrameDuration = CMTime(value: 1, timescale: rate)
                    d.unlockForConfiguration()
                } else {
                    self.say("Resolusi/fps ini tidak didukung")
                }
            }

            if m == .photo && s.canAddOutput(self.metaOut) {
                s.addOutput(self.metaOut)
                self.metaOut.setMetadataObjectsDelegate(self, queue: .main)
                if self.metaOut.availableMetadataObjectTypes.contains(.qr) { self.metaOut.metadataObjectTypes = [.qr] }
            }

            for out in [self.videoOut as AVCaptureOutput, self.photoOut] {
                if let c = out.connection(with: .video) {
                    if c.isVideoOrientationSupported { c.videoOrientation = .portrait }
                    if c.isVideoMirroringSupported {
                        c.automaticallyAdjustsVideoMirroring = false
                        c.isVideoMirrored = isFront && mirror
                    }
                    if out === self.videoOut && c.isVideoStabilizationSupported {
                        c.preferredVideoStabilizationMode = (stab && m == .video) ? .standard : .off
                    }
                }
            }
            s.commitConfiguration()
            if !s.isRunning { s.startRunning() }
            self.fov = Double(d.activeFormat.videoFieldOfView)
            DispatchQueue.main.async { self.setZoom(1); self.applyEV(); self.updateTorch(); self.applyPro() }
        }
    }

    func applyPro() {
        guard let d = device, (try? d.lockForConfiguration()) != nil else { return }
        defer { d.unlockForConfiguration() }
        guard usePro else { return }
        if pro.manual && d.isExposureModeSupported(.custom) {
            var dur = CMTime(value: 1, timescale: shutterSpeeds[pro.shutter])
            dur = CMTimeMaximum(dur, d.activeFormat.minExposureDuration)
            dur = CMTimeMinimum(dur, d.activeFormat.maxExposureDuration)
            if mode.isVideo { dur = CMTimeMinimum(dur, d.activeVideoMinFrameDuration) }
            let iso = min(max(Float(pro.iso), d.activeFormat.minISO), d.activeFormat.maxISO)
            d.setExposureModeCustom(duration: dur, iso: iso, completionHandler: nil)
        } else if d.isExposureModeSupported(.continuousAutoExposure) {
            d.exposureMode = .continuousAutoExposure
        }
        if pro.lockWB && d.isWhiteBalanceModeSupported(.locked) && d.isLockingWhiteBalanceWithCustomDeviceGainsSupported {
            let t = AVCaptureDevice.WhiteBalanceTemperatureAndTintValues(temperature: Float(pro.kelvin), tint: 0)
            var g = d.deviceWhiteBalanceGains(for: t)
            let maxG = d.maxWhiteBalanceGain
            g.redGain = min(max(g.redGain, 1), maxG)
            g.greenGain = min(max(g.greenGain, 1), maxG)
            g.blueGain = min(max(g.blueGain, 1), maxG)
            d.setWhiteBalanceModeLocked(with: g, completionHandler: nil)
        } else if d.isWhiteBalanceModeSupported(.continuousAutoWhiteBalance) {
            d.whiteBalanceMode = .continuousAutoWhiteBalance
        }
        if pro.manualFocus && d.isLockingFocusWithCustomLensPositionSupported {
            d.setFocusModeLocked(lensPosition: Float(pro.focus), completionHandler: nil)
        } else if d.isFocusModeSupported(.continuousAutoFocus) {
            d.focusMode = .continuousAutoFocus
        }
    }

    func updateLevel() {
        if !levelOn { levelMotion.stopDeviceMotionUpdates(); return }
        levelMotion.deviceMotionUpdateInterval = 0.1
        levelMotion.startDeviceMotionUpdates(to: .main) { m, _ in
            if let g = m?.gravity { self.roll = atan2(g.x, -g.y) * 180 / .pi }
        }
    }

    func lockAEAF(_ p: CGPoint) {
        focus(p)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) {
            guard let d = self.device, (try? d.lockForConfiguration()) != nil else { return }
            if d.isFocusModeSupported(.locked) { d.focusMode = .locked }
            if d.isExposureModeSupported(.locked) { d.exposureMode = .locked }
            d.unlockForConfiguration()
            self.locked = true
        }
    }

    func startBurst() {
        guard mode == .photo, !recording, !night else { return }
        bursting = true
        burst(1)
    }
    func stopBurst() -> Bool {
        let was = bursting
        bursting = false
        return was
    }
    private func burst(_ n: Int) {
        take(livePhoto: false) { data, _ in
            guard let data = data else { self.bursting = false; return }
            self.save(photo: data, pairedVideo: nil)
            self.say("Burst \(n)")
            if self.bursting && n < 30 { self.burst(n + 1) }
        }
    }

    var hasUltraWide: Bool { device?.deviceType == .builtInDualWideCamera }

    func setZoom(_ z: Double) {
        zoom = z
        guard let d = device, (try? d.lockForConfiguration()) != nil else { return }
        let factor = CGFloat(z * (hasUltraWide ? 2 : 1))
        d.videoZoomFactor = min(max(factor, d.minAvailableVideoZoomFactor), d.maxAvailableVideoZoomFactor)
        d.unlockForConfiguration()
    }

    func applyEV() {
        guard let d = device, (try? d.lockForConfiguration()) != nil else { return }
        d.setExposureTargetBias(min(max(Float(ev), d.minExposureTargetBias), d.maxExposureTargetBias))
        d.unlockForConfiguration()
    }

    func updateTorch() {
        guard let d = device, d.hasTorch, (try? d.lockForConfiguration()) != nil else { return }
        d.torchMode = (flash && mode.isVideo) ? .on : .off
        d.unlockForConfiguration()
    }

    func focus(_ p: CGPoint) { // p: 0...1 dalam koordinat layar potret
        locked = false
        if usePro && (pro.manual || pro.manualFocus) { return }
        guard let d = device, (try? d.lockForConfiguration()) != nil else { return }
        let poi = CGPoint(x: p.y, y: front ? p.x : 1 - p.x)
        if d.isFocusPointOfInterestSupported { d.focusPointOfInterest = poi; d.focusMode = .autoFocus }
        if d.isExposurePointOfInterestSupported { d.exposurePointOfInterest = poi; d.exposureMode = .continuousAutoExposure }
        d.unlockForConfiguration()
    }

    // MARK: tombol shutter

    func shutter() {
        if countdown > 0 { return }
        if recording { stop(); return }
        if timerSec == 0 { fire(); return }
        countdown = timerSec
        Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { t in
            self.countdown -= 1
            if self.countdown <= 0 { t.invalidate(); self.fire() }
        }
    }

    private func fire() {
        if mode.isVideo {
            recording = true
            startClock()
            let m = mode
            dataQ.async { self.recMode = m; self.wantRecord = true }
        } else if mode == .pano {
            recording = true
            motion.deviceMotionUpdateInterval = 1.0 / 60
            motion.startDeviceMotionUpdates()
            dataQ.async { self.panoStrips = []; self.panoTime = nil; self.panoStep = 0; self.panoAngle = 0; self.panoOn = true }
            say("Geser pelan dari kiri ke kanan")
        } else if night && mode == .photo {
            say("Mode malam: tahan HP, jangan gerak")
            captureNight([], total: 8)
        } else {
            capturePhoto()
        }
    }

    private func stop() {
        recording = false
        clock?.invalidate()
        if mode == .pano { dataQ.async { self.finishPano() } }
        else { dataQ.async { self.finishVideo() } }
    }

    private func startClock() {
        elapsed = 0
        clock = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { _ in self.elapsed += 1 }
    }

    // MARK: foto

    private func settings(livePhoto: Bool) -> AVCapturePhotoSettings {
        let set = AVCapturePhotoSettings()
        if photoOut.supportedFlashModes.contains(.on) { set.flashMode = flash ? .on : .off }
        set.photoQualityPrioritization = hdr ? .quality : .balanced
        if livePhoto {
            set.livePhotoMovieFileURL = FileManager.default.temporaryDirectory
                .appendingPathComponent(UUID().uuidString + ".mov")
        }
        return set
    }

    private func take(livePhoto: Bool, _ done: @escaping (Data?, URL?) -> Void) {
        guard photoOut.connection(with: .video) != nil else { return }
        let set = settings(livePhoto: livePhoto)
        let id = set.uniqueID
        let job = PhotoJob { data, movie in
            DispatchQueue.main.async { self.jobs[id] = nil; done(data, movie) }
        }
        jobs[id] = job
        photoOut.capturePhoto(with: set, delegate: job)
    }

    private func capturePhoto() {
        let isLive = live && mode == .photo && photoOut.isLivePhotoCaptureEnabled
        let cfg = current()
        take(livePhoto: isLive) { data, movie in
            guard let data = data else { self.say("Gagal memotret"); return }
            if isLive {
                // Live Photo disimpan asli (tanpa style/aspek) agar foto dan videonya tetap berpasangan
                self.save(photo: data, pairedVideo: movie)
                return
            }
            self.dataQ.async {
                guard var img = CIImage(data: data, options: [.applyOrientationProperty: true]) else { return }
                img = normalize(img)
                if cfg.mode == .portrait { img = portraitBlur(img, fast: false) }
                self.saveImage(grade(crop(img, aspect: cfg.aspect), cfg))
            }
        }
    }

    private func captureNight(_ frames: [Data], total: Int) {
        if frames.count < total {
            take(livePhoto: false) { data, _ in
                guard let data = data else { self.say("Gagal memotret"); return }
                self.captureNight(frames + [data], total: total)
            }
            return
        }
        say("Memproses...")
        let cfg = current()
        dataQ.async {
            let images = frames.compactMap { CIImage(data: $0, options: [.applyOrientationProperty: true]) }
            guard var avg = images.first else { return }
            for (i, img) in images.enumerated().dropFirst() {
                let f = CIFilter.dissolveTransition()
                f.inputImage = avg
                f.targetImage = img
                f.time = 1 / Float(i + 1)
                avg = f.outputImage ?? avg
            }
            let lift = CIFilter.gammaAdjust()
            lift.inputImage = avg
            lift.power = 0.8
            let out = normalize(lift.outputImage ?? avg)
            self.saveImage(grade(crop(out, aspect: cfg.aspect), cfg))
        }
    }

    private func saveImage(_ img: CIImage) {
        guard let data = gpu.jpegRepresentation(of: img, colorSpace: CGColorSpaceCreateDeviceRGB()) else {
            say("Gagal menyimpan"); return
        }
        save(photo: data, pairedVideo: nil)
    }

    private func save(photo: Data, pairedVideo: URL?) {
        PHPhotoLibrary.shared().performChanges({
            let req = PHAssetCreationRequest.forAsset()
            req.addResource(with: .photo, data: photo, options: nil)
            if let url = pairedVideo {
                let opt = PHAssetResourceCreationOptions()
                opt.shouldMoveFile = true
                req.addResource(with: .pairedVideo, fileURL: url, options: opt)
            }
        }) { ok, _ in self.say(ok ? "Tersimpan di Foto" : "Gagal menyimpan, cek izin Foto") }
    }

    // MARK: frame video dan audio

    func captureOutput(_ output: AVCaptureOutput, didOutput sb: CMSampleBuffer, from connection: AVCaptureConnection) {
        if output == audioOut {
            if let power = connection.audioChannels.first?.averagePowerLevel {
                let level = Double(min(max((power + 50) / 50, 0), 1))
                DispatchQueue.main.async { self.audioLevel = level }
            }
            if recMode == .video, writer?.status == .writing, aIn?.isReadyForMoreMediaData == true,
               CMSampleBufferGetPresentationTimeStamp(sb) >= startTime {
                aIn?.append(sb)
            }
            return
        }
        guard let pb = CMSampleBufferGetImageBuffer(sb) else { return }
        let time = CMSampleBufferGetPresentationTimeStamp(sb)
        let cfg = current()
        let raw = CIImage(cvPixelBuffer: pb)
        frameCount += 1

        if panoOn { addPano(raw) }
        if wantRecord { record(raw, at: time, cfg: cfg) }

        if cfg.mode == .slomo && frameCount % 4 != 0 { return }
        if cfg.mode.isVideo && raw.extent.height > 3000 && frameCount % 2 != 0 { return }
        var img = cfg.mode.isVideo ? raw : crop(raw, aspect: cfg.aspect)
        if cfg.mode == .portrait { img = portraitBlur(img, fast: true) }
        var view = cfg
        view.source = img
        if cfg.histogram && frameCount % 8 == 0 { updateHistogram(img) }
        img = monitor(grade(img, cfg), view)
        DispatchQueue.main.async { self.preview.image = img; self.preview.draw() }
    }

    private func record(_ raw: CIImage, at time: CMTime, cfg: Config) {
        if writer == nil { makeWriter(size: raw.extent.size, at: time) }
        guard let w = writer, w.status == .writing, let v = vIn, let ad = adaptor, let pool = ad.pixelBufferPool else { return }
        var stamp = time
        if recMode == .timelapse {
            if lapseCount > 0 && CMTimeGetSeconds(time - lastLapse) < 0.5 { return }
            stamp = startTime + CMTime(value: CMTimeValue(lapseCount), timescale: 30)
        } else if recMode == .slomo {
            stamp = startTime + CMTimeMultiply(time - startTime, multiplier: 4)
        }
        guard v.isReadyForMoreMediaData else { return }
        var out: CVPixelBuffer?
        CVPixelBufferPoolCreatePixelBuffer(nil, pool, &out)
        guard let buf = out else { return }
        gpu.render(grade(raw, cfg), to: buf)
        ad.append(buf, withPresentationTime: stamp)
        if recMode == .timelapse { lastLapse = time; lapseCount += 1 }
    }

    private func makeWriter(size: CGSize, at time: CMTime) {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".mov")
        guard let w = try? AVAssetWriter(outputURL: url, fileType: .mov) else { return }
        let v = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.hevc,
            AVVideoWidthKey: Int(size.width),
            AVVideoHeightKey: Int(size.height)
        ])
        v.expectsMediaDataInRealTime = true
        let ad = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: v, sourcePixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferWidthKey as String: Int(size.width),
            kCVPixelBufferHeightKey as String: Int(size.height)
        ])
        w.add(v)
        aIn = nil
        if recMode == .video {
            let a = AVAssetWriterInput(mediaType: .audio,
                                       outputSettings: audioOut.recommendedAudioSettingsForAssetWriter(writingTo: .mov))
            a.expectsMediaDataInRealTime = true
            if w.canAdd(a) { w.add(a); aIn = a }
        }
        w.startWriting()
        w.startSession(atSourceTime: time)
        writer = w; vIn = v; adaptor = ad
        startTime = time
        lapseCount = 0
    }

    private func finishVideo() {
        wantRecord = false
        guard let w = writer else { return }
        writer = nil
        vIn?.markAsFinished()
        aIn?.markAsFinished()
        w.finishWriting {
            PHPhotoLibrary.shared().performChanges({
                PHAssetCreationRequest.forAsset().addResource(with: .video, fileURL: w.outputURL, options: nil)
            }) { ok, _ in self.say(ok ? "Video tersimpan" : "Gagal menyimpan video") }
        }
    }

    private func updateHistogram(_ img: CIImage) {
        let s = 64 / img.extent.width
        let small = img.transformed(by: CGAffineTransform(scaleX: s, y: s))
        let w = 64, h = max(1, Int(small.extent.height))
        var px = [UInt8](repeating: 0, count: w * h * 4)
        gpu.render(small, toBitmap: &px, rowBytes: w * 4, bounds: CGRect(x: 0, y: 0, width: w, height: h),
                   format: .RGBA8, colorSpace: CGColorSpaceCreateDeviceRGB())
        var bins = [CGFloat](repeating: 0, count: 32)
        for i in stride(from: 0, to: px.count, by: 4) {
            let l = (Int(px[i]) * 54 + Int(px[i + 1]) * 183 + Int(px[i + 2]) * 19) / 256
            bins[min(l / 8, 31)] += 1
        }
        let top = max(bins.max() ?? 1, 1)
        let result = bins.map { $0 / top }
        DispatchQueue.main.async { self.histogram = result }
    }

    // MARK: pano

    private func addPano(_ frame: CIImage) {
        // putaran terhadap sumbu vertikal, stabil walau HP dipegang tegak
        guard let m = motion.deviceMotion else { return }
        guard let last = panoTime else { panoTime = m.timestamp; return }
        panoTime = m.timestamp
        let w = m.rotationRate, g = m.gravity
        panoStep += (w.x * g.x + w.y * g.y + w.z * g.z) * (m.timestamp - last)
        let d = panoStep
        if d < 0.035 { return }
        let e = frame.extent
        let fx = Double(e.height) / 2 / tan(fov * .pi / 360)
        let width = min(CGFloat((fx * tan(d)).rounded()), e.width / 3)
        let strip = normalize(frame.cropped(to: CGRect(x: e.midX - width / 2, y: 0, width: width, height: e.height)))
        // salin ke memori agar buffer kamera bisa dipakai lagi
        guard let cg = gpu.createCGImage(strip, from: strip.extent) else { return }
        panoStrips.append(CIImage(cgImage: cg))
        panoStep = 0
        panoAngle += d
        if panoAngle > .pi {
            DispatchQueue.main.async { if self.recording { self.stop() } }
            panoOn = false
        }
    }

    private func finishPano() {
        panoOn = false
        motion.stopDeviceMotionUpdates()
        guard var result = panoStrips.first else { say("Pano kosong, geser ke kanan"); return }
        var x = result.extent.width
        for s in panoStrips.dropFirst() {
            result = s.transformed(by: CGAffineTransform(translationX: x, y: 0)).composited(over: result)
            x += s.extent.width
        }
        panoStrips = []
        saveImage(grade(result, current()))
    }
}

// MARK: - UI

enum Sheet { case none, panel, styles, exposure, pro }

extension Camera: AVCaptureMetadataOutputObjectsDelegate {
    func metadataOutput(_ output: AVCaptureMetadataOutput, didOutput objects: [AVMetadataObject], from connection: AVCaptureConnection) {
        guard let code = objects.first as? AVMetadataMachineReadableCodeObject, let text = code.stringValue, text != qr else { return }
        qr = text
        DispatchQueue.main.asyncAfter(deadline: .now() + 6) { if self.qr == text { self.qr = "" } }
    }
}

struct ContentView: View {
    @StateObject private var cam = Camera()
    @State private var sheet: Sheet = .none
    @State private var touchStart: Date?
    @State private var holdTimer: Timer?
    @State private var holding = false

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            VStack(spacing: 10) {
                topBar
                if cam.mode.isVideo { videoBar }
                viewfinder
                bottom
            }
            if sheet == .panel { VStack { Spacer(); panel } }
        }
        .onAppear { cam.start(); UIApplication.shared.isIdleTimerDisabled = true }
    }

    var topBar: some View {
        HStack(spacing: 20) {
            Button { cam.flash.toggle() } label: { icon(cam.flash ? "bolt.fill" : "bolt.slash", cam.flash) }
            if cam.mode == .photo {
                Button { cam.live.toggle() } label: { icon(cam.live ? "livephoto" : "livephoto.slash", cam.live) }
                Button { cam.night.toggle() } label: { icon("moon.fill", cam.night) }
            }
            Spacer()
            if cam.recording && cam.mode.isVideo {
                Text(String(format: "%02d:%02d", cam.elapsed / 60, cam.elapsed % 60))
                    .monospacedDigit().padding(4).background(Color.red).cornerRadius(5)
            }
            Spacer()
            Button { sheet = sheet == .pro ? .none : .pro } label: {
                Text("PRO").font(.system(size: 12, weight: .heavy))
                    .foregroundColor(sheet == .pro || cam.usePro ? .yellow : .white)
            }
            Button { sheet = sheet == .styles ? .none : .styles } label: { icon("circle.grid.3x3.fill", cam.style.preset != 0) }
            Button { sheet = sheet == .panel ? .none : .panel } label: { icon("chevron.up.circle", sheet == .panel) }
        }
        .padding(.horizontal, 20)
        .frame(height: 36)
    }

    func icon(_ name: String, _ on: Bool) -> some View {
        Image(systemName: name).font(.system(size: 20)).foregroundColor(on ? .yellow : .white)
    }

    var viewfinder: some View {
        GeometryReader { geo in
            ZStack {
                PreviewView(view: cam.preview)
                grid.allowsHitTesting(false)
                Color.clear.contentShape(Rectangle())
                    .gesture(DragGesture(minimumDistance: 0)
                        .onChanged { _ in if touchStart == nil { touchStart = Date() } }
                        .onEnded { v in
                            let long = Date().timeIntervalSince(touchStart ?? Date()) > 0.6
                            touchStart = nil
                            if sheet == .panel { sheet = .none; return }
                            let p = CGPoint(x: v.location.x / geo.size.width, y: v.location.y / geo.size.height)
                            if long { cam.lockAEAF(p) } else { cam.focus(p) }
                        })
                Monitors(cam: cam).allowsHitTesting(false)
                overlay
            }
        }
        .aspectRatio(ratio, contentMode: .fit)
        .frame(maxHeight: .infinity)
    }

    var ratio: CGFloat {
        if cam.mode.isVideo { return 9.0 / 16.0 }
        return [3.0 / 4.0, 1.0, 9.0 / 16.0][cam.aspect]
    }

    var grid: some View {
        GeometryReader { g in
            Path { p in
                for i in 1...2 {
                    let x = g.size.width * CGFloat(i) / 3, y = g.size.height * CGFloat(i) / 3
                    p.move(to: CGPoint(x: x, y: 0)); p.addLine(to: CGPoint(x: x, y: g.size.height))
                    p.move(to: CGPoint(x: 0, y: y)); p.addLine(to: CGPoint(x: g.size.width, y: y))
                }
            }.stroke(Color.white.opacity(0.3), lineWidth: 0.5)
        }
    }

    var overlay: some View {
        VStack {
            if !cam.message.isEmpty {
                Text(cam.message).font(.footnote).padding(8).background(.ultraThinMaterial).cornerRadius(10)
            }
            if cam.locked { Text("AE/AF TERKUNCI").font(.caption.bold()).foregroundColor(.black).padding(4).background(Color.yellow).cornerRadius(4) }
            if !cam.qr.isEmpty {
                Button {
                    if let u = URL(string: cam.qr), u.scheme?.hasPrefix("http") == true { UIApplication.shared.open(u) }
                    else { UIPasteboard.general.string = cam.qr; cam.say("Teks QR disalin") }
                } label: {
                    Text(cam.qr).lineLimit(1).font(.footnote).foregroundColor(.black).padding(8).background(Color.yellow).cornerRadius(10)
                }
            }
            Spacer()
            if cam.countdown > 0 { Text("\(cam.countdown)").font(.system(size: 90, weight: .thin)) }
            Spacer()
            if !cam.front && cam.mode != .pano && cam.mode != .slomo { zoomBar }
        }.padding(10)
    }

    var zoomBar: some View {
        HStack(spacing: 6) {
            ForEach([0.5, 1.0, 2.0], id: \.self) { z in
                if z >= 1 || cam.hasUltraWide {
                    Button { cam.setZoom(z) } label: {
                        Text(z == 0.5 ? "0,5" : "\(Int(z))×")
                            .font(.system(size: 13, weight: .bold))
                            .foregroundColor(cam.zoom == z ? .yellow : .white)
                            .frame(width: 36, height: 36)
                            .background(Circle().fill(Color.black.opacity(0.45)))
                    }
                }
            }
        }
    }

    @ViewBuilder var bottom: some View {
        if sheet == .styles {
            StyleEditor(cam: cam) { sheet = .none }
        } else {
            VStack(spacing: 14) {
                if sheet == .pro { ProSheet(cam: cam) }
                if sheet == .exposure {
                    HStack {
                        Text(String(format: "%.1f EV", cam.ev)).font(.footnote).foregroundColor(.yellow).frame(width: 60)
                        Slider(value: $cam.ev, in: -2...2).tint(.yellow)
                        Button("OK") { sheet = .none }
                    }.padding(.horizontal)
                }
                modeBar
                shutterRow
            }
        }
    }

    var modeBar: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 22) {
                    ForEach(Mode.allCases, id: \.self) { m in
                        Button { if !cam.recording { cam.mode = m } } label: {
                            Text(m.rawValue).font(.system(size: 13, weight: .semibold))
                                .foregroundColor(cam.mode == m ? .yellow : .white)
                        }.id(m)
                    }
                }.padding(.horizontal, 150)
            }
            .onAppear { proxy.scrollTo(cam.mode, anchor: .center) }
            .onChange(of: cam.mode) { m in withAnimation { proxy.scrollTo(m, anchor: .center) } }
        }
    }

    var shutterRow: some View {
        HStack {
            Button {
                if let url = URL(string: "photos-redirect://") { UIApplication.shared.open(url) }
            } label: { round("photo.on.rectangle") }
            Spacer()
            shutterButton
            Spacer()
            Button { if !cam.recording { cam.front.toggle() } } label: { round("arrow.triangle.2.circlepath") }
        }
        .padding(.horizontal, 30)
        .padding(.bottom, 8)
    }

    var shutterButton: some View {
        ZStack {
            Circle().stroke(Color.white, lineWidth: 4).frame(width: 74, height: 74)
            RoundedRectangle(cornerRadius: cam.recording ? 7 : 31)
                .fill(cam.mode.isVideo ? Color.red : Color.white)
                .frame(width: cam.recording ? 32 : 62, height: cam.recording ? 32 : 62)
        }
        .contentShape(Circle())
        .gesture(DragGesture(minimumDistance: 0)
            .onChanged { _ in
                if holding { return }
                holding = true
                holdTimer = Timer.scheduledTimer(withTimeInterval: 0.45, repeats: false) { _ in cam.startBurst() }
            }
            .onEnded { _ in
                holding = false
                holdTimer?.invalidate()
                if !cam.stopBurst() { cam.shutter() }
            })
    }

    var videoBar: some View {
        HStack(spacing: 8) {
            if cam.mode != .slomo {
                chip(cam.res4K ? "4K" : "1080p", cam.res4K) { cam.res4K.toggle() }
                chip("\(cam.fps) fps", cam.fps != 30) { cam.fps = cam.fps == 24 ? 30 : (cam.fps == 30 ? 60 : 24) }
            }
            chip("LOG", cam.log) { cam.log.toggle() }
            chip("STABIL", cam.stabil) { cam.stabil.toggle() }
            chip("2.39:1", cam.guide) { cam.guide.toggle() }
        }
        .disabled(cam.recording)
    }

    func chip(_ title: String, _ on: Bool, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title).font(.system(size: 11, weight: .bold, design: .monospaced))
                .foregroundColor(on ? .black : .white)
                .padding(.horizontal, 9).padding(.vertical, 5)
                .background(Capsule().fill(on ? Color.yellow : Color.white.opacity(0.14)))
        }
    }

    func round(_ name: String) -> some View {
        Image(systemName: name).foregroundColor(.white).frame(width: 48, height: 48)
            .background(Circle().fill(Color.white.opacity(0.15)))
    }

    var panel: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 3), spacing: 20) {
            tile("KILAT", cam.flash ? "bolt.fill" : "bolt.slash", cam.flash) { cam.flash.toggle() }
            tile("LIVE", cam.live ? "livephoto" : "livephoto.slash", cam.live) { cam.live.toggle() }
            tile("TIMER \(cam.timerSec == 0 ? "" : "\(cam.timerSec)s")", "timer", cam.timerSec != 0) {
                cam.timerSec = cam.timerSec == 0 ? 3 : (cam.timerSec == 3 ? 10 : 0)
            }
            tile("EKSPOSUR", "plusminus", cam.ev != 0) { sheet = .exposure }
            tile("STYLES", "circle.grid.3x3.fill", cam.style.preset != 0) { sheet = .styles }
            tile("ASPEK \(["4:3", "1:1", "16:9"][cam.aspect])", "aspectratio", cam.aspect != 0) {
                cam.aspect = (cam.aspect + 1) % 3
            }
            tile("MODE MALAM", "moon.fill", cam.night) { cam.night.toggle() }
            tile("HDR", "camera.filters", cam.hdr) { cam.hdr.toggle() }
        }
        .padding(22)
        .background(.ultraThinMaterial)
        .cornerRadius(44)
        .padding(10)
    }

    func tile(_ title: String, _ symbol: String, _ on: Bool, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 8) {
                Image(systemName: symbol).font(.system(size: 24)).foregroundColor(on ? .yellow : .white)
                    .frame(width: 62, height: 62).background(Circle().fill(Color.black.opacity(0.4)))
                Text(title).font(.system(size: 11)).tracking(1).foregroundColor(.white)
            }
        }
    }
}

struct StyleEditor: View {
    @ObservedObject var cam: Camera
    let close: () -> Void

    var body: some View {
        VStack(spacing: 10) {
            Text("TONE \(Int(cam.style.tone))   COLOR \(Int(cam.style.color))   PALETTE \(Int(cam.style.palette))")
                .font(.system(size: 12, weight: .semibold)).monospacedDigit()
            presets
            HStack {
                Button(action: close) { circle("xmark") }
                Spacer()
                pad
                Spacer()
                Button { cam.style = Style() } label: { circle("arrow.counterclockwise") }
            }.padding(.horizontal, 24)
            Slider(value: $cam.style.palette, in: 0...100).tint(.pink).frame(width: 180)
            HStack {
                Text("TEXTURE").font(.caption2)
                Slider(value: $cam.style.texture, in: -100...100).tint(.white)
                Text("GRAIN").font(.caption2)
                Slider(value: $cam.style.grain, in: 0...100).tint(.white)
            }.padding(.horizontal)
            Button { cam.shutter() } label: {
                Circle().fill(Color.white).frame(width: 52, height: 52)
            }.padding(.bottom, 4)
        }
    }

    var presets: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(Style.presets.indices, id: \.self) { i in
                    Button { cam.style.preset = i } label: {
                        Text(Style.presets[i].0).font(.system(size: 12, weight: .medium))
                            .foregroundColor(cam.style.preset == i ? .yellow : .white)
                            .padding(.horizontal, 10).padding(.vertical, 6)
                            .background(Capsule().fill(Color.white.opacity(0.12)))
                    }
                }
            }.padding(.horizontal)
        }
    }

    var pad: some View {
        let size: CGFloat = 130
        return ZStack {
            RoundedRectangle(cornerRadius: 22)
                .fill(LinearGradient(colors: [Color.gray.opacity(0.6), Color.pink.opacity(0.25)],
                                     startPoint: .topTrailing, endPoint: .bottomLeading))
            VStack(spacing: 11) {
                ForEach(0..<8, id: \.self) { _ in
                    HStack(spacing: 11) {
                        ForEach(0..<8, id: \.self) { _ in
                            Circle().fill(Color.white.opacity(0.4)).frame(width: 3, height: 3)
                        }
                    }
                }
            }
            Circle().fill(Color.white).frame(width: 24, height: 24).shadow(radius: 4)
                .offset(x: CGFloat(cam.style.color / 100) * size / 2,
                        y: CGFloat(-cam.style.tone / 100) * size / 2)
        }
        .frame(width: size, height: size)
        .contentShape(Rectangle())
        .gesture(DragGesture(minimumDistance: 0).onChanged { v in
            let x = min(max(v.location.x / size * 2 - 1, -1), 1)
            let y = min(max(1 - v.location.y / size * 2, -1), 1)
            cam.style.color = Double(x) * 100
            cam.style.tone = Double(y) * 100
        })
    }

    func circle(_ name: String) -> some View {
        Image(systemName: name).foregroundColor(.white).frame(width: 46, height: 46)
            .background(Circle().fill(Color.white.opacity(0.12)))
    }
}

struct Monitors: View {
    @ObservedObject var cam: Camera

    var body: some View {
        ZStack {
            if cam.guide {
                GeometryReader { g in
                    let h = min(g.size.width / 2.39, g.size.height)
                    Rectangle().stroke(Color.white, lineWidth: 1).frame(width: g.size.width, height: h)
                        .position(x: g.size.width / 2, y: g.size.height / 2)
                }
            }
            if cam.levelOn {
                Rectangle().fill(abs(cam.roll) < 1 ? Color.yellow : Color.white)
                    .frame(width: 140, height: 2).rotationEffect(.degrees(-cam.roll))
            }
            VStack {
                Spacer()
                HStack(alignment: .bottom) {
                    if cam.histogramOn { histogramView }
                    Spacer()
                    if cam.mode == .video { meter }
                }
            }.padding(.horizontal, 10).padding(.bottom, 60)
        }
    }

    var histogramView: some View {
        HStack(alignment: .bottom, spacing: 1) {
            ForEach(cam.histogram.indices, id: \.self) { i in
                Rectangle().fill(Color.white).frame(width: 2, height: max(1, cam.histogram[i] * 46))
            }
        }
        .padding(4).background(Color.black.opacity(0.5)).cornerRadius(4)
    }

    var meter: some View {
        ZStack(alignment: .bottom) {
            Capsule().fill(Color.black.opacity(0.5)).frame(width: 6, height: 60)
            Capsule().fill(cam.audioLevel > 0.9 ? Color.red : Color.green)
                .frame(width: 6, height: CGFloat(cam.audioLevel) * 60)
        }
    }
}

struct ProSheet: View {
    @ObservedObject var cam: Camera

    var body: some View {
        ScrollView {
            VStack(spacing: 10) {
                Toggle("Kontrol manual (lensa 1x)", isOn: $cam.usePro)
                if cam.usePro { manualControls }
                lookPicker
                tools
            }
            .font(.footnote)
            .tint(.yellow)
            .padding(.horizontal)
        }
        .frame(height: 210)
    }

    var manualControls: some View {
        VStack(spacing: 8) {
            Toggle("Shutter 1/\(shutterSpeeds[cam.pro.shutter])  ISO \(Int(cam.pro.iso))", isOn: $cam.pro.manual)
            if cam.pro.manual {
                Stepper("Ganti shutter", value: $cam.pro.shutter, in: 0...(shutterSpeeds.count - 1))
                Slider(value: $cam.pro.iso, in: 32...1600)
            }
            Toggle("White balance \(Int(cam.pro.kelvin))K", isOn: $cam.pro.lockWB)
            if cam.pro.lockWB { Slider(value: $cam.pro.kelvin, in: 2500...8000) }
            Toggle("Fokus manual", isOn: $cam.pro.manualFocus)
            if cam.pro.manualFocus { Slider(value: $cam.pro.focus, in: 0...1) }
        }
    }

    var lookPicker: some View {
        VStack(spacing: 8) {
            Picker("Look", selection: $cam.look) {
                ForEach(LUT.names.indices, id: \.self) { Text(LUT.names[$0]).tag($0) }
            }.pickerStyle(.menu)
            Toggle("Pratinjau look saat LOG", isOn: $cam.lutPreview)
        }
    }

    var tools: some View {
        VStack(spacing: 8) {
            Toggle("Histogram", isOn: $cam.histogramOn)
            Toggle("Zebra", isOn: $cam.zebra)
            Toggle("Focus peaking", isOn: $cam.peaking)
            Toggle("False color", isOn: $cam.falseColor)
            Toggle("Level horizon", isOn: $cam.levelOn)
            Toggle("Mirror kamera depan", isOn: $cam.mirrorFront)
        }
    }
}
