//
//  Kamera.swift
//  Native iOS Camera Application (iPhone 16–18 Pro Max Inspired)
//
//  Deployment Target: iOS 16.0+ (Swift 5.9+ / Xcode 15+)
//  Frameworks: SwiftUI, AVFoundation, Photos, CoreImage, Vision, CoreMotion, UIKit, AVKit
//
//  Required Info.plist Keys:
//  - NSCameraUsageDescription: "Kamera membutuhkan akses kamera untuk mengambil foto dan merekam video."
//  - NSMicrophoneUsageDescription: "Kamera membutuhkan akses mikrofon untuk merekam audio pada video."
//  - NSPhotoLibraryUsageDescription: "Kamera membutuhkan akses Galeri Foto untuk menampilkan dan memutar hasil tangkapan."
//  - NSPhotoLibraryAddUsageDescription: "Kamera membutuhkan izin untuk menyimpan foto dan video ke Galeri Foto."
//  - NSMotionUsageDescription: "Kamera menggunakan sensor gerak untuk indikator level horizon dan panduan panorama."
//

import SwiftUI
import AVFoundation
import Photos
import CoreImage
import CoreImage.CIFilterBuiltins
import CoreMotion
import Vision
import UIKit
import AVKit
import AudioToolbox
import UniformTypeIdentifiers

// MARK: - App Entry Point

@main
struct KameraApp: App {
    var body: some Scene {
        WindowGroup {
            CameraMainView()
                .preferredColorScheme(.dark)
                .statusBarHidden(true)
        }
    }
}

// MARK: - Core Enums & Models

enum CameraMode: String, CaseIterable, Identifiable, Codable {
    case timeLapse = "TIME-LAPSE"
    case sloMo = "SLO-MO"
    case cinematic = "CINEMATIC"
    case video = "VIDEO"
    case photo = "PHOTO"
    case portrait = "PORTRAIT"
    case pano = "PANO"
    case spatial = "SPATIAL"

    var id: String { rawValue }

    var displayTitle: String {
        switch self {
        case .timeLapse: return "TIME-LAPSE"
        case .sloMo: return "SLO-MO"
        case .cinematic: return "CINEMATIC"
        case .video: return "VIDEO"
        case .photo: return "PHOTO"
        case .portrait: return "PORTRAIT"
        case .pano: return "PANO"
        case .spatial: return "SPATIAL"
        }
    }

    var isVideoBased: Bool {
        switch self {
        case .video, .sloMo, .cinematic, .timeLapse, .spatial: return true
        case .photo, .portrait, .pano: return false
        }
    }
}

enum FlashMode: String, CaseIterable, Identifiable, Codable {
    case auto, on, off
    var id: String { rawValue }

    var icon: String {
        switch self {
        case .auto: return "bolt.badge.a.fill"
        case .on: return "bolt.fill"
        case .off: return "bolt.slash.fill"
        }
    }

    var label: String {
        switch self {
        case .auto: return "Auto"
        case .on: return "On"
        case .off: return "Off"
        }
    }

    var avMode: AVCaptureDevice.FlashMode {
        switch self {
        case .auto: return .auto
        case .on: return .on
        case .off: return .off
        }
    }
}

enum LivePhotoMode: String, CaseIterable, Identifiable, Codable {
    case auto, on, off
    var id: String { rawValue }
    var icon: String {
        switch self {
        case .off: return "livephoto.slash"
        case .on, .auto: return "livephoto"
        }
    }
    var label: String { rawValue.capitalized }
}

enum NightModeOption: String, CaseIterable, Identifiable, Codable {
    case auto, on, off
    var id: String { rawValue }
    var icon: String {
        switch self {
        case .off: return "moon.slash"
        case .auto, .on: return "moon.stars"
        }
    }
    var label: String { rawValue.capitalized }
}

enum AspectRatioOption: String, CaseIterable, Identifiable, Codable {
    case square = "1:1"
    case fourThree = "4:3"
    case sixteenNine = "16:9"
    var id: String { rawValue }

    var ratioValue: CGFloat {
        switch self {
        case .square: return 1.0
        case .fourThree: return 3.0 / 4.0
        case .sixteenNine: return 9.0 / 16.0
        }
    }
}

enum TimerOption: Int, CaseIterable, Identifiable, Codable {
    case off = 0
    case three = 3
    case five = 5
    case ten = 10
    var id: Int { rawValue }
    var label: String { self == .off ? "Off" : "\(rawValue)s" }
}

enum PhotoFormatOption: String, CaseIterable, Identifiable, Codable {
    case heif = "HEIF"
    case jpeg = "JPEG"
    case raw = "RAW"
    var id: String { rawValue }
}

enum PhotoResolutionOption: Int, CaseIterable, Identifiable, Codable {
    case mp12 = 12
    case mp24 = 24
    case mp48 = 48
    var id: Int { rawValue }
    var label: String { "\(rawValue)" }
    var displayName: String { "\(rawValue) MP" }
}

enum VideoResolutionOption: String, CaseIterable, Identifiable, Codable {
    case p1080 = "1080p"
    case p4K = "4K"
    var id: String { rawValue }
}

enum VideoFrameRateOption: Int, CaseIterable, Identifiable, Codable {
    case fps24 = 24
    case fps25 = 25
    case fps30 = 30
    case fps60 = 60
    case fps120 = 120
    case fps240 = 240
    var id: Int { rawValue }
    var label: String { "\(rawValue)" }
}

enum PhotographicStylePreset: String, CaseIterable, Identifiable, Codable {
    case standard = "Standard"
    case vibrant = "Vibrant"
    case natural = "Natural"
    case luminous = "Luminous"
    case dramatic = "Dramatic"
    case quiet = "Quiet"
    case cozy = "Cozy"
    case ethereal = "Ethereal"
    case mutedBW = "Muted B&W"
    case starkBW = "Stark B&W"

    var id: String { rawValue }

    /// Base values applied via our Core Image pipeline (alternative to Apple's proprietary styles).
    var defaultTone: Double {
        switch self {
        case .standard: return 0
        case .vibrant: return 10
        case .natural: return 0
        case .luminous: return 28
        case .dramatic: return -35
        case .quiet: return -15
        case .cozy: return -8
        case .ethereal: return 32
        case .mutedBW: return -10
        case .starkBW: return -40
        }
    }

    var defaultColor: Double {
        switch self {
        case .standard: return 0
        case .vibrant: return 45
        case .natural: return 5
        case .luminous: return 15
        case .dramatic: return 10
        case .quiet: return -25
        case .cozy: return 35
        case .ethereal: return -10
        case .mutedBW, .starkBW: return -100
        }
    }

    var defaultIntensity: Double {
        switch self {
        case .standard: return 50
        default: return 85
        }
    }

    var isMonochrome: Bool {
        self == .mutedBW || self == .starkBW
    }
}

struct PhotographicStyleConfig: Equatable, Codable {
    var preset: PhotographicStylePreset = .standard
    var tone: Double = 0         // -100...100
    var color: Double = 0        // -100...100
    var intensity: Double = 50   // 0...100
    var undertones: Double = 0   // -100...100
    var texture: Double = 0      // 0...100
    var grain: Double = 0        // 0...100

    mutating func selectPreset(_ newPreset: PhotographicStylePreset) {
        preset = newPreset
        tone = newPreset.defaultTone
        color = newPreset.defaultColor
        intensity = newPreset.defaultIntensity
        undertones = newPreset == .cozy ? 20 : (newPreset == .quiet ? -15 : 0)
        texture = 0
        grain = 0
    }

    mutating func reset() {
        tone = preset.defaultTone
        color = preset.defaultColor
        intensity = preset.defaultIntensity
        undertones = 0
        texture = 0
        grain = 0
    }

    var isModified: Bool {
        preset != .standard || tone != 0 || color != 0 || intensity != 50 || undertones != 0 || texture != 0 || grain != 0
    }
}

enum CameraFilterOption: String, CaseIterable, Identifiable, Codable {
    case original = "Original"
    case vivid = "Vivid"
    case vividWarm = "Vivid Warm"
    case vividCool = "Vivid Cool"
    case dramatic = "Dramatic"
    case dramaticWarm = "Dramatic Warm"
    case dramaticCool = "Dramatic Cool"
    case mono = "Mono"
    case silvertone = "Silvertone"
    case noir = "Noir"

    var id: String { rawValue }
}

enum PortraitLightingOption: String, CaseIterable, Identifiable, Codable {
    case natural = "Natural Light"
    case studio = "Studio Light"
    case contour = "Contour Light"
    case stage = "Stage Light"
    case stageMono = "Stage Light Mono"
    case highKeyMono = "High-Key Light Mono"

    var id: String { rawValue }

    var shortLabel: String {
        switch self {
        case .natural: return "NATURAL"
        case .studio: return "STUDIO"
        case .contour: return "CONTOUR"
        case .stage: return "STAGE"
        case .stageMono: return "STAGE MONO"
        case .highKeyMono: return "HIGH-KEY"
        }
    }

    var icon: String {
        switch self {
        case .natural: return "cube"
        case .studio: return "circle.lefthalf.filled"
        case .contour: return "circle.righthalf.filled"
        case .stage: return "person.crop.circle.fill"
        case .stageMono: return "person.crop.circle"
        case .highKeyMono: return "sun.max.circle"
        }
    }
}

enum ControlsDrawerTab: String, CaseIterable, Identifiable {
    case flash = "FLASH"
    case live = "LIVE"
    case timer = "TIMER"
    case exposure = "EXPOSURE"
    case style = "STYLE"
    case aspect = "ASPECT"
    case filter = "FILTER"
    case macro = "MACRO"
    case format = "FORMAT"
    case resolution = "RES"
    case fps = "FPS"
    case actionMode = "ACTION"
    case audio = "AUDIO"
    case whiteBalance = "WB"
    case proRes = "PRORES"

    var id: String { rawValue }
}

struct ZoomStop: Identifiable, Equatable {
    let id = UUID()
    let factor: CGFloat       // Displayed zoom factor relative to 1x wide lens
    let label: String
    let isOptical: Bool
}

struct CapturedMediaItem: Identifiable, Equatable {
    let id: String            // PHAsset localIdentifier
    let creationDate: Date
    let mediaType: PHAssetMediaType
    let duration: TimeInterval
    let pixelWidth: Int
    let pixelHeight: Int
    let asset: PHAsset

    static func == (lhs: CapturedMediaItem, rhs: CapturedMediaItem) -> Bool {
        lhs.id == rhs.id
    }
}

// MARK: - Core Image Processing Pipeline

/// Applies Photographic Style adjustments, Filters, Aspect Ratio crop, and Portrait effects
/// using Core Image (and Vision person segmentation as a fallback for depth blur).
final class ImageProcessingPipeline: @unchecked Sendable {
    static let shared = ImageProcessingPipeline()
    let context = CIContext(options: [.useSoftwareRenderer: false])

    func process(
        ciImage: CIImage,
        style: PhotographicStyleConfig,
        filter: CameraFilterOption,
        aspectRatio: AspectRatioOption? = nil,
        portraitEnabled: Bool = false,
        aperture: Double = 2.8,
        lighting: PortraitLightingOption = .natural
    ) -> CIImage {
        var output = ciImage

        // 1. Apply Photographic Style (Core Image alternative)
        if style.isModified {
            output = applyStyle(style, to: output)
        }

        // 2. Apply Filter
        if filter != .original {
            output = applyFilter(filter, to: output)
        }

        // 3. Apply Portrait blur & lighting if requested
        if portraitEnabled {
            output = applyPortraitEffect(to: output, aperture: aperture, lighting: lighting)
        }

        // 4. Aspect Ratio Crop
        if let ratio = aspectRatio, ratio != .fourThree {
            output = crop(output, to: ratio)
        }

        return output
    }

    func applyStyle(_ style: PhotographicStyleConfig, to input: CIImage) -> CIImage {
        let strength = style.intensity / 100.0
        var image = input

        // Tone (Exposure / Contrast / Highlights-Shadows balance)
        let evShift = Float((style.tone / 100.0) * 0.75 * strength)
        let exposure = CIFilter.exposureAdjust()
        exposure.inputImage = image
        exposure.ev = evShift
        if let out = exposure.outputImage { image = out }

        let colorControls = CIFilter.colorControls()
        colorControls.inputImage = image
        let contrastDelta = Float((style.preset == .dramatic || style.preset == .starkBW ? 0.25 : 0.08) * strength)
        colorControls.contrast = max(0.75, min(1.45, 1.0 + contrastDelta - Float(style.tone / 400.0)))

        if style.preset.isMonochrome {
            colorControls.saturation = 0.0
        } else {
            let satShift = Float((style.color / 100.0) * 0.65 * strength)
            colorControls.saturation = max(0.0, min(1.85, 1.0 + satShift))
        }
        if let out = colorControls.outputImage { image = out }

        // Undertones (Temperature shift)
        if abs(style.undertones) > 0.5 && !style.preset.isMonochrome {
            let temp = CIFilter.temperatureAndTint()
            temp.inputImage = image
            let shift = CGFloat(style.undertones * 18.0 * strength)
            temp.neutral = CIVector(x: 6500 - shift, y: 0)
            temp.targetNeutral = CIVector(x: 6500, y: 0)
            if let out = temp.outputImage { image = out }
        }

        // Texture (Unsharp mask)
        if style.texture > 1.0 {
            let sharpen = CIFilter.sharpenLuminance()
            sharpen.inputImage = image
            sharpen.sharpness = Float((style.texture / 100.0) * 0.9)
            if let out = sharpen.outputImage { image = out }
        }

        // Film Grain overlay
        if style.grain > 1.0 {
            let noise = CIFilter.randomGenerator()
            if let noiseImage = noise.outputImage?.cropped(to: image.extent) {
                let grainFilter = CIFilter.colorMatrix()
                let alpha = CGFloat((style.grain / 100.0) * 0.08)
                grainFilter.inputImage = noiseImage
                grainFilter.rVector = CIVector(x: 0.2, y: 0.2, z: 0.2, w: 0)
                grainFilter.gVector = CIVector(x: 0.2, y: 0.2, z: 0.2, w: 0)
                grainFilter.bVector = CIVector(x: 0.2, y: 0.2, z: 0.2, w: 0)
                grainFilter.aVector = CIVector(x: 0, y: 0, z: 0, w: alpha)
                if let grainOut = grainFilter.outputImage {
                    let blend = CIFilter.sourceOverCompositing()
                    blend.inputImage = grainOut
                    blend.backgroundImage = image
                    if let out = blend.outputImage { image = out }
                }
            }
        }

        return image
    }

    func applyFilter(_ filter: CameraFilterOption, to input: CIImage) -> CIImage {
        switch filter {
        case .original:
            return input
        case .vivid:
            let f = CIFilter.colorControls()
            f.inputImage = input
            f.saturation = 1.38
            f.contrast = 1.12
            return f.outputImage ?? input
        case .vividWarm:
            let f = CIFilter.colorControls()
            f.inputImage = input
            f.saturation = 1.32
            f.contrast = 1.10
            let t = CIFilter.temperatureAndTint()
            t.inputImage = f.outputImage ?? input
            t.neutral = CIVector(x: 5600, y: 0)
            t.targetNeutral = CIVector(x: 6500, y: 0)
            return t.outputImage ?? input
        case .vividCool:
            let f = CIFilter.colorControls()
            f.inputImage = input
            f.saturation = 1.32
            f.contrast = 1.10
            let t = CIFilter.temperatureAndTint()
            t.inputImage = f.outputImage ?? input
            t.neutral = CIVector(x: 7800, y: 0)
            t.targetNeutral = CIVector(x: 6500, y: 0)
            return t.outputImage ?? input
        case .dramatic:
            let f = CIFilter.colorControls()
            f.inputImage = input
            f.contrast = 1.30
            f.brightness = -0.05
            f.saturation = 0.85
            return f.outputImage ?? input
        case .dramaticWarm:
            let f = CIFilter.colorControls()
            f.inputImage = input
            f.contrast = 1.28
            f.brightness = -0.04
            f.saturation = 0.88
            let t = CIFilter.temperatureAndTint()
            t.inputImage = f.outputImage ?? input
            t.neutral = CIVector(x: 5500, y: 0)
            t.targetNeutral = CIVector(x: 6500, y: 0)
            return t.outputImage ?? input
        case .dramaticCool:
            let f = CIFilter.colorControls()
            f.inputImage = input
            f.contrast = 1.28
            f.brightness = -0.04
            f.saturation = 0.82
            let t = CIFilter.temperatureAndTint()
            t.inputImage = f.outputImage ?? input
            t.neutral = CIVector(x: 7900, y: 0)
            t.targetNeutral = CIVector(x: 6500, y: 0)
            return t.outputImage ?? input
        case .mono:
            let f = CIFilter.photoEffectMono()
            f.inputImage = input
            return f.outputImage ?? input
        case .silvertone:
            let f = CIFilter.photoEffectTonal()
            f.inputImage = input
            return f.outputImage ?? input
        case .noir:
            let f = CIFilter.photoEffectNoir()
            f.inputImage = input
            return f.outputImage ?? input
        }
    }

    /// Vision-based person segmentation fallback for Portrait blur + lighting
    func applyPortraitEffect(to input: CIImage, aperture: Double, lighting: PortraitLightingOption) -> CIImage {
        let blurRadius = max(2.0, min(28.0, (16.0 - aperture) * 1.9))
        let blurred = input.clampedToExtent()
            .applyingGaussianBlur(sigma: blurRadius)
            .cropped(to: input.extent)

        var composited = input
        let request = VNGeneratePersonSegmentationRequest()
        request.qualityLevel = .balanced
        request.outputPixelFormat = kCVPixelFormatType_OneComponent8

        let handler = VNImageRequestHandler(ciImage: input, options: [:])
        do {
            try handler.perform([request])
            if let maskBuffer = request.results?.first?.pixelBuffer {
                var maskImage = CIImage(cvPixelBuffer: maskBuffer)
                let scaleX = input.extent.width / maskImage.extent.width
                let scaleY = input.extent.height / maskImage.extent.height
                maskImage = maskImage.transformed(by: CGAffineTransform(scaleX: scaleX, y: scaleY))
                    .applyingGaussianBlur(sigma: 2.0)
                    .cropped(to: input.extent)

                let blend = CIFilter.blendWithMask()
                blend.inputImage = input
                blend.backgroundImage = (lighting == .stage || lighting == .stageMono)
                    ? CIImage(color: .black).cropped(to: input.extent)
                    : (lighting == .highKeyMono ? CIImage(color: .white).cropped(to: input.extent) : blurred)
                blend.maskImage = maskImage
                if let out = blend.outputImage { composited = out }
            }
        } catch {
            // If segmentation fails, apply subtle vignette without destroying subject
            composited = input
        }

        switch lighting {
        case .natural:
            return composited
        case .studio:
            let f = CIFilter.exposureAdjust()
            f.inputImage = composited
            f.ev = 0.25
            return f.outputImage ?? composited
        case .contour:
            let f = CIFilter.colorControls()
            f.inputImage = composited
            f.contrast = 1.22
            return f.outputImage ?? composited
        case .stage:
            return composited
        case .stageMono:
            let f = CIFilter.photoEffectMono()
            f.inputImage = composited
            return f.outputImage ?? composited
        case .highKeyMono:
            let f = CIFilter.photoEffectNoir()
            f.inputImage = composited
            let exp = CIFilter.exposureAdjust()
            exp.inputImage = f.outputImage ?? composited
            exp.ev = 0.65
            return exp.outputImage ?? composited
        }
    }

    func crop(_ image: CIImage, to aspect: AspectRatioOption) -> CIImage {
        let extent = image.extent
        let currentRatio = extent.width / extent.height
        let targetRatio = aspect.ratioValue

        var newWidth = extent.width
        var newHeight = extent.height

        if currentRatio > targetRatio {
            newWidth = extent.height * targetRatio
        } else {
            newHeight = extent.width / targetRatio
        }

        let originX = extent.origin.x + (extent.width - newWidth) / 2.0
        let originY = extent.origin.y + (extent.height - newHeight) / 2.0
        return image.cropped(to: CGRect(x: originX, y: originY, width: newWidth, height: newHeight))
            .transformed(by: CGAffineTransform(translationX: -originX, y: -originY))
    }

    func renderCGImage(from ciImage: CIImage) -> CGImage? {
        context.createCGImage(ciImage, from: ciImage.extent)
    }

    /// Generates a real-time SwiftUI Color/contrast approximation for smooth 60fps preview overlay
    func previewFilterUIImage(from ciImage: CIImage) -> UIImage? {
        guard let cg = context.createCGImage(ciImage, from: ciImage.extent) else { return nil }
        return UIImage(cgImage: cg)
    }
}

// MARK: - CameraSettings

final class CameraSettings: ObservableObject {
    private let defaults = UserDefaults.standard

    // CAMERA
    @Published var preserveSettings: Bool { didSet { defaults.set(preserveSettings, forKey: "preserveSettings") } }
    @Published var showGrid: Bool { didSet { defaults.set(showGrid, forKey: "showGrid") } }
    @Published var showLevel: Bool { didSet { defaults.set(showLevel, forKey: "showLevel") } }
    @Published var mirrorFrontCamera: Bool { didSet { defaults.set(mirrorFrontCamera, forKey: "mirrorFrontCamera") } }
    @Published var lensCorrection: Bool { didSet { defaults.set(lensCorrection, forKey: "lensCorrection") } }
    @Published var macroControlEnabled: Bool { didSet { defaults.set(macroControlEnabled, forKey: "macroControlEnabled") } }
    @Published var defaultMode: CameraMode { didSet { defaults.set(defaultMode.rawValue, forKey: "defaultMode") } }
    @Published var lastUsedMode: CameraMode { didSet { defaults.set(lastUsedMode.rawValue, forKey: "lastUsedMode") } }

    // PHOTO
    @Published var photoFormat: PhotoFormatOption { didSet { defaults.set(photoFormat.rawValue, forKey: "photoFormat") } }
    @Published var photoResolution: PhotoResolutionOption { didSet { defaults.set(photoResolution.rawValue, forKey: "photoResolution") } }
    @Published var defaultLivePhoto: LivePhotoMode { didSet { defaults.set(defaultLivePhoto.rawValue, forKey: "defaultLivePhoto") } }

    // VIDEO
    @Published var defaultVideoResolution: VideoResolutionOption { didSet { defaults.set(defaultVideoResolution.rawValue, forKey: "defaultVideoResolution") } }
    @Published var defaultVideoFPS: VideoFrameRateOption { didSet { defaults.set(defaultVideoFPS.rawValue, forKey: "defaultVideoFPS") } }
    @Published var hdrVideoEnabled: Bool { didSet { defaults.set(hdrVideoEnabled, forKey: "hdrVideoEnabled") } }
    @Published var videoStabilizationEnabled: Bool { didSet { defaults.set(videoStabilizationEnabled, forKey: "videoStabilizationEnabled") } }
    @Published var audioRecordingEnabled: Bool { didSet { defaults.set(audioRecordingEnabled, forKey: "audioRecordingEnabled") } }

    // INTERFACE
    @Published var hapticFeedback: Bool { didSet { defaults.set(hapticFeedback, forKey: "hapticFeedback") } }
    @Published var shutterSound: Bool { didSet { defaults.set(shutterSound, forKey: "shutterSound") } }
    @Published var darkInterface: Bool { didSet { defaults.set(darkInterface, forKey: "darkInterface") } }
    @Published var showZoomLabels: Bool { didSet { defaults.set(showZoomLabels, forKey: "showZoomLabels") } }

    // Preserved photographic state
    @Published var styleConfig: PhotographicStyleConfig {
        didSet {
            if let data = try? JSONEncoder().encode(styleConfig) {
                defaults.set(data, forKey: "styleConfig")
            }
        }
    }

    init() {
        self.preserveSettings = defaults.object(forKey: "preserveSettings") as? Bool ?? true
        self.showGrid = defaults.object(forKey: "showGrid") as? Bool ?? true
        self.showLevel = defaults.object(forKey: "showLevel") as? Bool ?? true
        self.mirrorFrontCamera = defaults.object(forKey: "mirrorFrontCamera") as? Bool ?? true
        self.lensCorrection = defaults.object(forKey: "lensCorrection") as? Bool ?? true
        self.macroControlEnabled = defaults.object(forKey: "macroControlEnabled") as? Bool ?? true
        self.defaultMode = CameraMode(rawValue: defaults.string(forKey: "defaultMode") ?? "") ?? .photo
        self.lastUsedMode = CameraMode(rawValue: defaults.string(forKey: "lastUsedMode") ?? "") ?? .photo

        self.photoFormat = PhotoFormatOption(rawValue: defaults.string(forKey: "photoFormat") ?? "") ?? .heif
        self.photoResolution = PhotoResolutionOption(rawValue: defaults.integer(forKey: "photoResolution")) ?? .mp24
        self.defaultLivePhoto = LivePhotoMode(rawValue: defaults.string(forKey: "defaultLivePhoto") ?? "") ?? .auto

        self.defaultVideoResolution = VideoResolutionOption(rawValue: defaults.string(forKey: "defaultVideoResolution") ?? "") ?? .p4K
        self.defaultVideoFPS = VideoFrameRateOption(rawValue: defaults.integer(forKey: "defaultVideoFPS")) ?? .fps30
        self.hdrVideoEnabled = defaults.object(forKey: "hdrVideoEnabled") as? Bool ?? true
        self.videoStabilizationEnabled = defaults.object(forKey: "videoStabilizationEnabled") as? Bool ?? true
        self.audioRecordingEnabled = defaults.object(forKey: "audioRecordingEnabled") as? Bool ?? true

        self.hapticFeedback = defaults.object(forKey: "hapticFeedback") as? Bool ?? true
        self.shutterSound = defaults.object(forKey: "shutterSound") as? Bool ?? true
        self.darkInterface = defaults.object(forKey: "darkInterface") as? Bool ?? true
        self.showZoomLabels = defaults.object(forKey: "showZoomLabels") as? Bool ?? true

        if let data = defaults.data(forKey: "styleConfig"),
           let decoded = try? JSONDecoder().decode(PhotographicStyleConfig.self, from: data) {
            self.styleConfig = decoded
        } else {
            self.styleConfig = PhotographicStyleConfig()
        }
    }

    func resetAll() {
        preserveSettings = true
        showGrid = true
        showLevel = true
        mirrorFrontCamera = true
        lensCorrection = true
        macroControlEnabled = true
        defaultMode = .photo
        lastUsedMode = .photo
        photoFormat = .heif
        photoResolution = .mp24
        defaultLivePhoto = .auto
        defaultVideoResolution = .p4K
        defaultVideoFPS = .fps30
        hdrVideoEnabled = true
        videoStabilizationEnabled = true
        audioRecordingEnabled = true
        hapticFeedback = true
        shutterSound = true
        darkInterface = true
        showZoomLabels = true
        styleConfig = PhotographicStyleConfig()
    }
}

// MARK: - PhotoCaptureManager

final class PhotoCaptureManager: NSObject, @unchecked Sendable {
    let photoOutput = AVCapturePhotoOutput()

    private var activeDelegates: [Int64: PhotoCaptureDelegate] = [:]
    private let delegateQueue = DispatchQueue(label: "com.kamera.photoDelegates")

    var onPhotoSaved: ((UIImage?, Error?) -> Void)?
    var isRawSupported: Bool {
        !photoOutput.availableRawPhotoPixelFormatTypes.isEmpty
    }
    var isAppleProRAWSupported: Bool {
        photoOutput.isAppleProRAWSupported
    }
    var isLivePhotoSupported: Bool {
        photoOutput.isLivePhotoCaptureSupported
    }

    func configurePhotoOutput(for mode: CameraMode, maxResolution: PhotoResolutionOption) {
        if #available(iOS 17.0, *) {
            photoOutput.isResponsiveCaptureEnabled = photoOutput.isResponsiveCaptureSupported
            photoOutput.isFastCapturePrioritizationEnabled = photoOutput.isFastCapturePrioritizationSupported
            photoOutput.isAutoDeferredPhotoDeliveryEnabled = photoOutput.isAutoDeferredPhotoDeliverySupported
        }
        photoOutput.isLivePhotoCaptureEnabled = photoOutput.isLivePhotoCaptureSupported && (mode == .photo)
        if photoOutput.isDepthDataDeliverySupported {
            photoOutput.isDepthDataDeliveryEnabled = (mode == .portrait)
        }
        if isAppleProRAWSupported {
            photoOutput.isAppleProRAWEnabled = (mode == .photo)
        }
        photoOutput.maxPhotoQualityPrioritization = .quality
    }

    func capturePhoto(
        flashMode: FlashMode,
        livePhotoMode: LivePhotoMode,
        format: PhotoFormatOption,
        style: PhotographicStyleConfig,
        filter: CameraFilterOption,
        aspectRatio: AspectRatioOption,
        isPortrait: Bool,
        aperture: Double,
        lighting: PortraitLightingOption,
        isFrontCamera: Bool,
        mirrorFront: Bool,
        playSound: Bool
    ) {
        let settings: AVCapturePhotoSettings

        if format == .raw, let rawType = photoOutput.availableRawPhotoPixelFormatTypes.first {
            if isAppleProRAWSupported,
               let proRawType = photoOutput.availableRawPhotoPixelFormatTypes.first(where: {
                   AVCapturePhotoOutput.isAppleProRAWPixelFormat($0)
               }) {
                settings = AVCapturePhotoSettings(rawPixelFormatType: proRawType)
            } else {
                settings = AVCapturePhotoSettings(rawPixelFormatType: rawType)
            }
        } else if format == .heif && photoOutput.availablePhotoCodecTypes.contains(.hevc) {
            settings = AVCapturePhotoSettings(format: [AVVideoCodecKey: AVVideoCodecType.hevc])
        } else {
            settings = AVCapturePhotoSettings(format: [AVVideoCodecKey: AVVideoCodecType.jpeg])
        }

        if photoOutput.supportedFlashModes.contains(flashMode.avMode) {
            settings.flashMode = flashMode.avMode
        }

        settings.maxPhotoDimensions = photoOutput.maxPhotoDimensions
        settings.photoQualityPrioritization = .quality

        if photoOutput.isLivePhotoCaptureEnabled && livePhotoMode != .off && format != .raw {
            let tempURL = FileManager.default.temporaryDirectory
                .appendingPathComponent("live_\(UUID().uuidString).mov")
            settings.livePhotoMovieFileURL = tempURL
        }

        if let connection = photoOutput.connection(with: .video) {
            if #available(iOS 17.0, *) {
                if connection.isVideoRotationAngleSupported(90) {
                    connection.videoRotationAngle = 90
                }
            } else if connection.isVideoOrientationSupported {
                connection.videoOrientation = .portrait
            }
            if isFrontCamera && connection.isVideoMirroringSupported {
                connection.isVideoMirrored = mirrorFront
            }
        }

        let uniqueID = settings.uniqueID
        let delegate = PhotoCaptureDelegate(
            uniqueID: uniqueID,
            style: style,
            filter: filter,
            aspectRatio: aspectRatio,
            isPortrait: isPortrait,
            aperture: aperture,
            lighting: lighting,
            saveRaw: (format == .raw),
            playSound: playSound
        ) { [weak self] id, thumbnail, error in
            self?.delegateQueue.async {
                self?.activeDelegates.removeValue(forKey: id)
            }
            self?.onPhotoSaved?(thumbnail, error)
        }

        delegateQueue.async {
            self.activeDelegates[uniqueID] = delegate
        }
        photoOutput.capturePhoto(with: settings, delegate: delegate)
    }
}

private final class PhotoCaptureDelegate: NSObject, AVCapturePhotoCaptureDelegate, @unchecked Sendable {
    let uniqueID: Int64
    let style: PhotographicStyleConfig
    let filter: CameraFilterOption
    let aspectRatio: AspectRatioOption
    let isPortrait: Bool
    let aperture: Double
    let lighting: PortraitLightingOption
    let saveRaw: Bool
    let playSound: Bool
    let completion: (Int64, UIImage?, Error?) -> Void

    private var photoData: Data?
    private var livePhotoMovieURL: URL?

    init(
        uniqueID: Int64,
        style: PhotographicStyleConfig,
        filter: CameraFilterOption,
        aspectRatio: AspectRatioOption,
        isPortrait: Bool,
        aperture: Double,
        lighting: PortraitLightingOption,
        saveRaw: Bool,
        playSound: Bool,
        completion: @escaping (Int64, UIImage?, Error?) -> Void
    ) {
        self.uniqueID = uniqueID
        self.style = style
        self.filter = filter
        self.aspectRatio = aspectRatio
        self.isPortrait = isPortrait
        self.aperture = aperture
        self.lighting = lighting
        self.saveRaw = saveRaw
        self.playSound = playSound
        self.completion = completion
    }

    func photoOutput(_ output: AVCapturePhotoOutput, willCapturePhotoFor resolvedSettings: AVCaptureResolvedPhotoSettings) {
        if !playSound {
            AudioServicesDisposeSystemSoundID(1108)
        }
    }

    func photoOutput(_ output: AVCapturePhotoOutput, didFinishProcessingPhoto photo: AVCapturePhoto, error: Error?) {
        if let error = error {
            completion(uniqueID, nil, error)
            return
        }
        guard let rawData = photo.fileDataRepresentation() else {
            return
        }

        if saveRaw {
            self.photoData = rawData
            return
        }

        // Apply Core Image pipeline for Photographic Style, Filter, Portrait, and Aspect Ratio
        let needsProcessing = style.isModified || filter != .original || isPortrait || aspectRatio != .fourThree
        if needsProcessing,
           let baseImage = UIImage(data: rawData),
           let orientedCI = CIImage(data: rawData, options: [.applyOrientationProperty: true]) {
            let processedCI = ImageProcessingPipeline.shared.process(
                ciImage: orientedCI,
                style: style,
                filter: filter,
                aspectRatio: aspectRatio,
                portraitEnabled: isPortrait,
                aperture: aperture,
                lighting: lighting
            )
            if let cgImage = ImageProcessingPipeline.shared.renderCGImage(from: processedCI) {
                let processedUI = UIImage(cgImage: cgImage, scale: baseImage.scale, orientation: .up)
                self.photoData = processedUI.jpegData(compressionQuality: 0.94)
            } else {
                self.photoData = rawData
            }
        } else {
            self.photoData = rawData
        }
    }

    func photoOutput(_ output: AVCapturePhotoOutput, didFinishProcessingLivePhotoToMovieFileAt outputFileURL: URL, duration: CMTime, photoDisplayTime: CMTime, resolvedSettings: AVCaptureResolvedPhotoSettings, error: Error?) {
        if error == nil {
            self.livePhotoMovieURL = outputFileURL
        }
    }

    func photoOutput(_ output: AVCapturePhotoOutput, didFinishCaptureFor resolvedSettings: AVCaptureResolvedPhotoSettings, error: Error?) {
        if let error = error {
            completion(uniqueID, nil, error)
            return
        }
        guard let data = self.photoData else {
            completion(uniqueID, nil, NSError(domain: "Kamera", code: -1, userInfo: [NSLocalizedDescriptionKey: "Data foto tidak tersedia."]))
            return
        }

        let liveURL = self.livePhotoMovieURL
        let previewThumb = UIImage(data: data)

        PHPhotoLibrary.shared().performChanges({
            let request = PHAssetCreationRequest.forAsset()
            let options = PHAssetResourceCreationOptions()
            options.shouldMoveFile = false
            request.addResource(with: .photo, data: data, options: options)

            if let movieURL = liveURL {
                let videoOptions = PHAssetResourceCreationOptions()
                videoOptions.shouldMoveFile = true
                request.addResource(with: .pairedVideo, fileURL: movieURL, options: videoOptions)
            }
        }) { [uniqueID, completion] success, saveError in
            if !success, let movieURL = liveURL {
                try? FileManager.default.removeItem(at: movieURL)
            }
            completion(uniqueID, success ? previewThumb : nil, saveError)
        }
    }
}

// MARK: - VideoRecordingManager (Video, QuickTake, Slo-Mo, Time-Lapse)

final class VideoRecordingManager: NSObject, @unchecked Sendable {
    let movieOutput = AVCaptureMovieFileOutput()

    // Time-lapse AVAssetWriter state (memory-safe frame sampling)
    private var assetWriter: AVAssetWriter?
    private var writerInput: AVAssetWriterInput?
    private var pixelBufferAdaptor: AVAssetWriterInputPixelBufferAdaptor?
    private var timeLapseURL: URL?
    private var timeLapseFrameIndex: Int64 = 0
    private var lastTimeLapseSampleTime: CMTime = .invalid
    private(set) var isRecordingTimeLapse = false
    private let timeLapseIntervalSeconds: Double = 0.5
    private let timeLapseOutputFPS: Int32 = 24

    // Panorama frame stitcher state
    private(set) var isCapturingPanorama = false
    private var panoStrips: [CGImage] = []
    private var lastPanoCaptureTime: TimeInterval = 0
    private let maxPanoStrips = 28

    var onRecordingStarted: (() -> Void)?
    var onRecordingFinished: ((URL?, Error?) -> Void)?
    var onPanoramaProgress: ((Double, UIImage?) -> Void)?
    var onPanoramaFinished: ((UIImage?, Error?) -> Void)?

    var isRecordingMovie: Bool { movieOutput.isRecording }

    func configureMovieOutput(stabilizationEnabled: Bool, actionMode: Bool) {
        if let connection = movieOutput.connection(with: .video) {
            if #available(iOS 17.0, *) {
                if connection.isVideoRotationAngleSupported(90) {
                    connection.videoRotationAngle = 90
                }
            } else if connection.isVideoOrientationSupported {
                connection.videoOrientation = .portrait
            }
            if connection.isVideoStabilizationSupported {
                if actionMode {
                    connection.preferredVideoStabilizationMode = .cinematicExtended
                } else if stabilizationEnabled {
                    connection.preferredVideoStabilizationMode = .auto
                } else {
                    connection.preferredVideoStabilizationMode = .off
                }
            }
        }
    }

    func startMovieRecording(mirrorFront: Bool, isFrontCamera: Bool) {
        guard !movieOutput.isRecording else { return }

        if let connection = movieOutput.connection(with: .video) {
            if #available(iOS 17.0, *) {
                if connection.isVideoRotationAngleSupported(90) {
                    connection.videoRotationAngle = 90
                }
            } else if connection.isVideoOrientationSupported {
                connection.videoOrientation = .portrait
            }
            if isFrontCamera && connection.isVideoMirroringSupported {
                connection.isVideoMirrored = mirrorFront
            }
        }

        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("video_\(UUID().uuidString).mov")
        movieOutput.startRecording(to: url, recordingDelegate: self)
    }

    func stopMovieRecording() {
        guard movieOutput.isRecording else { return }
        movieOutput.stopRecording()
    }

    // MARK: Time-Lapse (AVAssetWriter)

    func startTimeLapse(size: CGSize = CGSize(width: 1080, height: 1920)) throws {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("timelapse_\(UUID().uuidString).mov")
        try? FileManager.default.removeItem(at: url)

        let writer = try AVAssetWriter(outputURL: url, fileType: .mov)
        let videoSettings: [String: Any] = [
            AVVideoCodecKey: AVVideoCodecType.h264,
            AVVideoWidthKey: Int(size.width),
            AVVideoHeightKey: Int(size.height),
            AVVideoCompressionPropertiesKey: [
                AVVideoAverageBitRateKey: 12_000_000
            ]
        ]

        let input = AVAssetWriterInput(mediaType: .video, outputSettings: videoSettings)
        input.expectsMediaDataInRealTime = true

        let attrs: [String: Any] = [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferWidthKey as String: Int(size.width),
            kCVPixelBufferHeightKey as String: Int(size.height)
        ]
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(
            assetWriterInput: input,
            sourcePixelBufferAttributes: attrs
        )

        if writer.canAdd(input) {
            writer.add(input)
        }

        writer.startWriting()
        writer.startSession(atSourceTime: .zero)

        self.assetWriter = writer
        self.writerInput = input
        self.pixelBufferAdaptor = adaptor
        self.timeLapseURL = url
        self.timeLapseFrameIndex = 0
        self.lastTimeLapseSampleTime = .invalid
        self.isRecordingTimeLapse = true
        onRecordingStarted?()
    }

    func appendTimeLapseSampleBuffer(_ sampleBuffer: CMSampleBuffer) {
        guard isRecordingTimeLapse,
              let input = writerInput,
              let adaptor = pixelBufferAdaptor,
              input.isReadyForMoreMediaData,
              let pixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer) else {
            return
        }

        let pts = CMSampleBufferGetPresentationTimeStamp(sampleBuffer)
        if lastTimeLapseSampleTime.isValid {
            let elapsed = CMTimeGetSeconds(CMTimeSubtract(pts, lastTimeLapseSampleTime))
            if elapsed < timeLapseIntervalSeconds { return }
        }

        let frameTime = CMTime(value: timeLapseFrameIndex, timescale: timeLapseOutputFPS)
        if adaptor.append(pixelBuffer, withPresentationTime: frameTime) {
            lastTimeLapseSampleTime = pts
            timeLapseFrameIndex += 1
        }
    }

    func stopTimeLapse() {
        guard isRecordingTimeLapse, let writer = assetWriter, let input = writerInput else { return }
        isRecordingTimeLapse = false
        input.markAsFinished()
        let url = timeLapseURL

        writer.finishWriting { [weak self] in
            self?.assetWriter = nil
            self?.writerInput = nil
            self?.pixelBufferAdaptor = nil

            if writer.status == .completed, let outputURL = url {
                self?.saveVideoToPhotoLibrary(url: outputURL) { saved, err in
                    self?.onRecordingFinished?(saved ? outputURL : nil, err)
                }
            } else {
                self?.onRecordingFinished?(nil, writer.error)
            }
        }
    }

    // MARK: Panorama Strip Capture (Core Image Composite Fallback)

    func startPanorama() {
        panoStrips.removeAll()
        lastPanoCaptureTime = 0
        isCapturingPanorama = true
    }

    func appendPanoramaSampleBuffer(_ sampleBuffer: CMSampleBuffer) {
        guard isCapturingPanorama else { return }
        let now = CACurrentMediaTime()
        guard now - lastPanoCaptureTime >= 0.22 else { return }
        guard let buffer = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }

        lastPanoCaptureTime = now
        let ciImage = CIImage(cvPixelBuffer: buffer).oriented(.right)
        let extent = ciImage.extent

        // Slice center vertical strip to simulate sweeping panorama capture
        let stripWidth = extent.width * 0.22
        let stripRect = CGRect(
            x: extent.midX - stripWidth / 2,
            y: extent.minY,
            width: stripWidth,
            height: extent.height
        )
        let cropped = ciImage.cropped(to: stripRect)
        if let cg = ImageProcessingPipeline.shared.renderCGImage(from: cropped) {
            panoStrips.append(cg)
            let progress = min(1.0, Double(panoStrips.count) / Double(maxPanoStrips))
            let preview = stitchPanoramaStrips(panoStrips)
            onPanoramaProgress?(progress, preview)

            if panoStrips.count >= maxPanoStrips {
                stopPanorama()
            }
        }
    }

    func stopPanorama() {
        guard isCapturingPanorama else { return }
        isCapturingPanorama = false
        guard !panoStrips.isEmpty else {
            onPanoramaFinished?(nil, NSError(domain: "Kamera", code: -2, userInfo: [NSLocalizedDescriptionKey: "Tidak ada frame panorama."]))
            return
        }

        let finalImage = stitchPanoramaStrips(panoStrips)
        panoStrips.removeAll()

        if let image = finalImage, let data = image.jpegData(compressionQuality: 0.92) {
            PHPhotoLibrary.shared().performChanges({
                let req = PHAssetCreationRequest.forAsset()
                req.addResource(with: .photo, data: data, options: nil)
            }) { [weak self] success, err in
                self?.onPanoramaFinished?(success ? image : nil, err)
            }
        } else {
            onPanoramaFinished?(nil, NSError(domain: "Kamera", code: -3, userInfo: [NSLocalizedDescriptionKey: "Gagal menyusun panorama."]))
        }
    }

    private func stitchPanoramaStrips(_ strips: [CGImage]) -> UIImage? {
        guard let first = strips.first else { return nil }
        let stripHeight = min(CGFloat(first.height), 900)
        let scale = stripHeight / CGFloat(first.height)
        let singleWidth = CGFloat(first.width) * scale
        let totalWidth = singleWidth * CGFloat(strips.count)

        UIGraphicsBeginImageContextWithOptions(CGSize(width: totalWidth, height: stripHeight), true, 1.0)
        for (idx, cg) in strips.enumerated() {
            let ui = UIImage(cgImage: cg)
            ui.draw(in: CGRect(x: CGFloat(idx) * singleWidth, y: 0, width: singleWidth + 1.0, height: stripHeight))
        }
        let stitched = UIGraphicsGetImageFromCurrentImageContext()
        UIGraphicsEndImageContext()
        return stitched
    }

    // MARK: Photos Library Save Helper

    fileprivate func saveVideoToPhotoLibrary(url: URL, completion: @escaping (Bool, Error?) -> Void) {
        PHPhotoLibrary.shared().performChanges({
            PHAssetChangeRequest.creationRequestForAssetFromVideo(atFileURL: url)
        }) { success, error in
            if !success {
                try? FileManager.default.removeItem(at: url)
            }
            completion(success, error)
        }
    }
}

extension VideoRecordingManager: AVCaptureFileOutputRecordingDelegate {
    func fileOutput(_ output: AVCaptureFileOutput, didStartRecordingTo fileURL: URL, from connections: [AVCaptureConnection]) {
        onRecordingStarted?()
    }

    func fileOutput(_ output: AVCaptureFileOutput, didFinishRecordingTo outputFileURL: URL, from connections: [AVCaptureConnection], error: Error?) {
        if let error = error {
            let nsErr = error as NSError
            let finishedSuccessfully = (nsErr.userInfo[AVErrorRecordingSuccessfullyFinishedKey] as? Bool) ?? false
            if !finishedSuccessfully {
                onRecordingFinished?(nil, error)
                return
            }
        }
        saveVideoToPhotoLibrary(url: outputFileURL) { [weak self] success, saveErr in
            self?.onRecordingFinished?(success ? outputFileURL : nil, saveErr)
        }
    }
}

// MARK: - CameraManager (AVCaptureSession & Hardware Control)

final class CameraManager: NSObject, @unchecked Sendable {
    let session = AVCaptureSession()
    let sessionQueue = DispatchQueue(label: "com.kamera.sessionQueue")
    private let videoDataQueue = DispatchQueue(label: "com.kamera.videoDataQueue")

    let photoManager = PhotoCaptureManager()
    let videoManager = VideoRecordingManager()
    let videoDataOutput = AVCaptureVideoDataOutput()

    private var currentVideoDevice: AVCaptureDevice?
    private var currentVideoInput: AVCaptureDeviceInput?
    private var currentAudioInput: AVCaptureDeviceInput?
    private var isConfigured = false

    private(set) var currentPosition: AVCaptureDevice.Position = .back
    private(set) var currentZoomFactor: CGFloat = 1.0
    private(set) var maxZoomFactor: CGFloat = 10.0
    private(set) var minZoomFactor: CGFloat = 1.0
    private(set) var displayZoomFactor: CGFloat = 1.0
    private(set) var availableZoomStops: [ZoomStop] = []
    private(set) var isMacroActive = false
    private(set) var supportsSpatialVideo = false
    private(set) var supportsHDRVideo = false
    private(set) var supportsProRes = false
    private(set) var supportedVideoCombos: [VideoResolutionOption: [VideoFrameRateOption]] = [:]

    // Filtered live preview callback (only emitted when style/filter active)
    var shouldEmitFilteredPreview: Bool = false
    var currentStyleConfig: PhotographicStyleConfig = PhotographicStyleConfig()
    var currentFilterOption: CameraFilterOption = .original
    var onFilteredPreviewFrame: ((UIImage?) -> Void)?
    var onSessionError: ((String) -> Void)?
    var onInterruption: ((Bool, String?) -> Void)?
    var onZoomChanged: ((CGFloat, Bool) -> Void)?
    var onCapabilitiesUpdated: (() -> Void)?

    // CoreMotion horizon level
    private let motionManager = CMMotionManager()
    var onLevelUpdate: ((Double, Bool) -> Void)? // roll degrees, isLevel

    override init() {
        super.init()
        registerNotifications()
    }

    deinit {
        NotificationCenter.default.removeObserver(self)
        motionManager.stopDeviceMotionUpdates()
    }

    func startMotionUpdates() {
        guard motionManager.isDeviceMotionAvailable else { return }
        motionManager.deviceMotionUpdateInterval = 1.0 / 30.0
        motionManager.startDeviceMotionUpdates(to: .main) { [weak self] data, _ in
            guard let gravity = data?.gravity else { return }
            let angle = atan2(gravity.y, gravity.x) + .pi / 2.0
            let degrees = angle * 180.0 / .pi
            let normalized = ((degrees + 180).truncatingRemainder(dividingBy: 360)) - 180
            let isLevel = abs(normalized) < 1.2
            self?.onLevelUpdate?(normalized, isLevel)
        }
    }

    func stopMotionUpdates() {
        motionManager.stopDeviceMotionUpdates()
    }

    func configureAndStart(mode: CameraMode, settings: CameraSettings) {
        sessionQueue.async { [weak self] in
            guard let self else { return }
            if !self.isConfigured {
                self.configureSession(mode: mode, settings: settings)
                self.isConfigured = true
            }
            if !self.session.isRunning {
                self.session.startRunning()
            }
        }
    }

    func stopSession() {
        sessionQueue.async { [weak self] in
            guard let self else { return }
            if self.session.isRunning {
                self.session.stopRunning()
            }
        }
    }

    private func discoverBackDevice() -> AVCaptureDevice? {
        let deviceTypes: [AVCaptureDevice.DeviceType] = [
            .builtInTripleCamera,
            .builtInDualWideCamera,
            .builtInDualCamera,
            .builtInWideAngleCamera
        ]
        let discovery = AVCaptureDevice.DiscoverySession(
            deviceTypes: deviceTypes,
            mediaType: .video,
            position: .back
        )
        return discovery.devices.first
    }

    private func discoverFrontDevice() -> AVCaptureDevice? {
        let discovery = AVCaptureDevice.DiscoverySession(
            deviceTypes: [.builtInTrueDepthCamera, .builtInWideAngleCamera],
            mediaType: .video,
            position: .front
        )
        return discovery.devices.first
    }

    private func configureSession(mode: CameraMode, settings: CameraSettings) {
        session.beginConfiguration()
        defer {
            session.commitConfiguration()
            onCapabilitiesUpdated?()
        }

        session.sessionPreset = mode.isVideoBased ? .high : .photo

        // Video Input
        let device = (currentPosition == .back ? discoverBackDevice() : discoverFrontDevice())
        guard let targetDevice = device else {
            onSessionError?("Perangkat kamera tidak tersedia.")
            return
        }

        do {
            let input = try AVCaptureDeviceInput(device: targetDevice)
            if session.canAddInput(input) {
                session.addInput(input)
                currentVideoInput = input
                currentVideoDevice = targetDevice
                inspectCapabilities(for: targetDevice)
            } else {
                onSessionError?("Tidak dapat menambahkan input kamera.")
            }
        } catch {
            onSessionError?("Gagal mengakses kamera: \(error.localizedDescription)")
        }

        // Audio Input
        if settings.audioRecordingEnabled,
           let audioDevice = AVCaptureDevice.default(for: .audio),
           let audioInput = try? AVCaptureDeviceInput(device: audioDevice),
           session.canAddInput(audioInput) {
            session.addInput(audioInput)
            currentAudioInput = audioInput
        }

        // Photo Output
        if session.canAddOutput(photoManager.photoOutput) {
            session.addOutput(photoManager.photoOutput)
            photoManager.configurePhotoOutput(for: mode, maxResolution: settings.photoResolution)
        }

        // Movie Output
        if session.canAddOutput(videoManager.movieOutput) {
            session.addOutput(videoManager.movieOutput)
            videoManager.configureMovieOutput(stabilizationEnabled: settings.videoStabilizationEnabled, actionMode: false)
        }

        // Video Data Output (Time-Lapse, Panorama, Live Filtered Preview)
        videoDataOutput.alwaysDiscardsLateVideoFrames = true
        videoDataOutput.videoSettings = [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA]
        videoDataOutput.setSampleBufferDelegate(self, queue: videoDataQueue)
        if session.canAddOutput(videoDataOutput) {
            session.addOutput(videoDataOutput)
            if let conn = videoDataOutput.connection(with: .video) {
                if #available(iOS 17.0, *) {
                    if conn.isVideoRotationAngleSupported(90) {
                        conn.videoRotationAngle = 90
                    }
                } else if conn.isVideoOrientationSupported {
                    conn.videoOrientation = .portrait
                }
            }
        }
    }

    private func inspectCapabilities(for device: AVCaptureDevice) {
        minZoomFactor = device.minAvailableVideoZoomFactor
        maxZoomFactor = min(device.maxAvailableVideoZoomFactor, 25.0)

        // Determine optical switch-over zoom stops relative to 1x wide lens
        var stops: [ZoomStop] = []
        let switchOvers = device.virtualDeviceSwitchOverVideoZoomFactors.map { CGFloat($0.doubleValue) }

        if device.deviceType == .builtInTripleCamera && switchOvers.count >= 2 {
            // 0.5x Ultra Wide, 1x Wide, 2x (sensor crop), 5x/4x Tele
            let wideFactor = switchOvers[0]
            let teleFactor = switchOvers[1] / wideFactor
            stops.append(ZoomStop(factor: 0.5, label: ".5", isOptical: true))
            stops.append(ZoomStop(factor: 1.0, label: "1x", isOptical: true))
            stops.append(ZoomStop(factor: 2.0, label: "2", isOptical: true))
            let roundedTele = teleFactor >= 4.5 ? 5.0 : (teleFactor >= 3.5 ? 4.0 : (teleFactor >= 2.5 ? 3.0 : teleFactor))
            stops.append(ZoomStop(factor: roundedTele, label: "\(Int(roundedTele))", isOptical: true))
            if maxZoomFactor / wideFactor >= 8.0 {
                stops.append(ZoomStop(factor: 8.0, label: "8", isOptical: false))
            }
        } else if device.deviceType == .builtInDualWideCamera {
            stops.append(ZoomStop(factor: 0.5, label: ".5", isOptical: true))
            stops.append(ZoomStop(factor: 1.0, label: "1x", isOptical: true))
            stops.append(ZoomStop(factor: 2.0, label: "2", isOptical: true))
        } else {
            stops.append(ZoomStop(factor: 1.0, label: "1x", isOptical: true))
            if maxZoomFactor >= 2.0 {
                stops.append(ZoomStop(factor: 2.0, label: "2", isOptical: false))
            }
        }
        availableZoomStops = stops

        // Check supported resolution + FPS combinations from actual hardware formats
        var combos: [VideoResolutionOption: Set<VideoFrameRateOption>] = [.p1080: [], .p4K: []]
        var hdrFound = false
        var spatialFound = false

        for format in device.formats {
            let dims = CMVideoFormatDescriptionGetDimensions(format.formatDescription)
            let is4K = dims.width >= 3840 || dims.height >= 2160
            let is1080 = (dims.width >= 1920 && dims.width < 3840) || (dims.height >= 1080 && dims.height < 2160)

            if format.isVideoHDRSupported { hdrFound = true }
            if #available(iOS 17.2, *) {
                if format.isHighestPhotoQualitySupported && device.deviceType == .builtInDualWideCamera || device.deviceType == .builtInTripleCamera {
                    spatialFound = true
                }
            }

            for range in format.videoSupportedFrameRateRanges {
                for fps in VideoFrameRateOption.allCases {
                    if range.minFrameRate <= Double(fps.rawValue) && Double(fps.rawValue) <= range.maxFrameRate {
                        if is4K { combos[.p4K, default: []].insert(fps) }
                        if is1080 { combos[.p1080, default: []].insert(fps) }
                    }
                }
            }
        }

        supportedVideoCombos = combos.mapValues { Array($0).sorted(by: { $0.rawValue < $1.rawValue }) }
        supportsHDRVideo = hdrFound
        supportsSpatialVideo = spatialFound && currentPosition == .back
        supportsProRes = device.deviceType == .builtInTripleCamera || device.deviceType == .builtInDualWideCamera
    }

    func switchCamera(mode: CameraMode, settings: CameraSettings) {
        sessionQueue.async { [weak self] in
            guard let self else { return }
            let newPos: AVCaptureDevice.Position = (self.currentPosition == .back) ? .front : .back
            let newDevice = (newPos == .back) ? self.discoverBackDevice() : self.discoverFrontDevice()
            guard let target = newDevice, let newInput = try? AVCaptureDeviceInput(device: target) else {
                self.onSessionError?("Tidak dapat beralih kamera.")
                return
            }

            self.session.beginConfiguration()
            if let oldInput = self.currentVideoInput {
                self.session.removeInput(oldInput)
            }
            if self.session.canAddInput(newInput) {
                self.session.addInput(newInput)
                self.currentVideoInput = newInput
                self.currentVideoDevice = target
                self.currentPosition = newPos
                self.inspectCapabilities(for: target)
                self.photoManager.configurePhotoOutput(for: mode, maxResolution: settings.photoResolution)
                self.displayZoomFactor = 1.0
                self.currentZoomFactor = 1.0
            } else if let oldInput = self.currentVideoInput {
                self.session.addInput(oldInput)
            }
            self.session.commitConfiguration()
            self.onZoomChanged?(1.0, false)
            self.onCapabilitiesUpdated?()
        }
    }

    func reconfigureForMode(
        _ mode: CameraMode,
        settings: CameraSettings,
        videoRes: VideoResolutionOption,
        videoFPS: VideoFrameRateOption,
        actionMode: Bool
    ) {
        sessionQueue.async { [weak self] in
            guard let self, let device = self.currentVideoDevice else { return }
            self.session.beginConfiguration()

            let desiredPreset: AVCaptureSession.Preset = mode.isVideoBased ? .high : .photo
            if self.session.canSetSessionPreset(desiredPreset) {
                self.session.sessionPreset = desiredPreset
            }

            self.photoManager.configurePhotoOutput(for: mode, maxResolution: settings.photoResolution)
            self.videoManager.configureMovieOutput(stabilizationEnabled: settings.videoStabilizationEnabled, actionMode: actionMode)

            if mode == .sloMo {
                self.applyVideoFormat(device: device, resolution: .p1080, fps: .fps120, hdr: false)
            } else if mode.isVideoBased {
                self.applyVideoFormat(device: device, resolution: videoRes, fps: videoFPS, hdr: settings.hdrVideoEnabled)
            }

            self.session.commitConfiguration()
        }
    }

    private func applyVideoFormat(device: AVCaptureDevice, resolution: VideoResolutionOption, fps: VideoFrameRateOption, hdr: Bool) {
        let targetWidth = resolution == .p4K ? 3840 : 1920
        let targetFPS = Double(fps.rawValue)

        let matchingFormat = device.formats.first { format in
            let dims = CMVideoFormatDescriptionGetDimensions(format.formatDescription)
            let matchesRes = (resolution == .p4K) ? dims.width >= targetWidth : (dims.width >= 1920 && dims.width < 3840)
            let matchesFPS = format.videoSupportedFrameRateRanges.contains {
                $0.minFrameRate <= targetFPS && targetFPS <= $0.maxFrameRate
            }
            return matchesRes && matchesFPS
        }

        guard let format = matchingFormat else { return }
        do {
            try device.lockForConfiguration()
            device.activeFormat = format
            device.activeVideoMinFrameDuration = CMTime(value: 1, timescale: CMTimeScale(fps.rawValue))
            device.activeVideoMaxFrameDuration = CMTime(value: 1, timescale: CMTimeScale(fps.rawValue))
            if hdr && format.isVideoHDRSupported {
                device.automaticallyAdjustsVideoHDREnabled = false
                device.isVideoHDREnabled = true
            } else {
                device.automaticallyAdjustsVideoHDREnabled = true
            }
            device.unlockForConfiguration()
        } catch {
            onSessionError?("Format video tidak dapat diterapkan.")
        }
    }

    func setDisplayZoom(_ displayFactor: CGFloat, animated: Bool = true) {
        sessionQueue.async { [weak self] in
            guard let self, let device = self.currentVideoDevice else { return }
            let wideBase: CGFloat = (device.deviceType == .builtInTripleCamera || device.deviceType == .builtInDualWideCamera)
                ? CGFloat(device.virtualDeviceSwitchOverVideoZoomFactors.first?.doubleValue ?? 2.0)
                : 1.0

            let rawTarget = max(self.minZoomFactor, min(self.maxZoomFactor, displayFactor * wideBase))
            do {
                try device.lockForConfiguration()
                if animated {
                    device.ramp(toVideoZoomFactor: rawTarget, withRate: 18.0)
                } else {
                    device.cancelVideoZoomRamp()
                    device.videoZoomFactor = rawTarget
                }
                device.unlockForConfiguration()
                self.currentZoomFactor = rawTarget
                self.displayZoomFactor = rawTarget / wideBase
                self.isMacroActive = (self.currentPosition == .back && displayFactor < 0.9 && device.minimumFocusDistance <= 250)
                self.onZoomChanged?(self.displayZoomFactor, self.isMacroActive)
            } catch {
                self.onSessionError?("Gagal mengubah zoom.")
            }
        }
    }

    func focusAndExpose(at devicePoint: CGPoint) {
        sessionQueue.async { [weak self] in
            guard let self, let device = self.currentVideoDevice else { return }
            do {
                try device.lockForConfiguration()
                if device.isFocusPointOfInterestSupported && device.isFocusModeSupported(.autoFocus) {
                    device.focusPointOfInterest = devicePoint
                    device.focusMode = .autoFocus
                }
                if device.isExposurePointOfInterestSupported && device.isExposureModeSupported(.autoExpose) {
                    device.exposurePointOfInterest = devicePoint
                    device.exposureMode = .autoExpose
                }
                device.isSubjectAreaChangeMonitoringEnabled = true
                device.unlockForConfiguration()
            } catch {
                // Ignore transient focus lock errors
            }
        }
    }

    func setExposureBias(_ ev: Float) {
        sessionQueue.async { [weak self] in
            guard let self, let device = self.currentVideoDevice else { return }
            let clamped = max(device.minExposureTargetBias, min(device.maxExposureTargetBias, ev))
            do {
                try device.lockForConfiguration()
                device.setExposureTargetBias(clamped, completionHandler: nil)
                device.unlockForConfiguration()
            } catch {
                // Ignore transient exposure errors
            }
        }
    }

    func setWhiteBalanceLocked(_ locked: Bool) {
        sessionQueue.async { [weak self] in
            guard let self, let device = self.currentVideoDevice else { return }
            do {
                try device.lockForConfiguration()
                if device.isWhiteBalanceModeSupported(locked ? .locked : .continuousAutoWhiteBalance) {
                    device.whiteBalanceMode = locked ? .locked : .continuousAutoWhiteBalance
                }
                device.unlockForConfiguration()
            } catch {}
        }
    }

    func setAudioEnabled(_ enabled: Bool) {
        sessionQueue.async { [weak self] in
            guard let self else { return }
            self.session.beginConfiguration()
            if enabled {
                if self.currentAudioInput == nil,
                   let audioDevice = AVCaptureDevice.default(for: .audio),
                   let audioInput = try? AVCaptureDeviceInput(device: audioDevice),
                   self.session.canAddInput(audioInput) {
                    self.session.addInput(audioInput)
                    self.currentAudioInput = audioInput
                }
            } else if let existing = self.currentAudioInput {
                self.session.removeInput(existing)
                self.currentAudioInput = nil
            }
            self.session.commitConfiguration()
        }
    }

    private func registerNotifications() {
        NotificationCenter.default.addObserver(
            forName: .AVCaptureSessionRuntimeError,
            object: session,
            queue: .main
        ) { [weak self] note in
            if let error = note.userInfo?[AVCaptureSessionErrorKey] as? AVError {
                self?.onSessionError?("Kesalahan sesi kamera: \(error.localizedDescription)")
            }
        }

        NotificationCenter.default.addObserver(
            forName: .AVCaptureSessionWasInterrupted,
            object: session,
            queue: .main
        ) { [weak self] note in
            let reason = note.userInfo?[AVCaptureSessionInterruptionReasonKey] as? Int
            let msg: String
            switch reason {
            case AVCaptureSession.InterruptionReason.videoDeviceInUseByAnotherClient.rawValue:
                msg = "Kamera sedang digunakan aplikasi lain."
            case AVCaptureSession.InterruptionReason.audioDeviceInUseByAnotherClient.rawValue:
                msg = "Mikrofon sedang digunakan aplikasi lain."
            default:
                msg = "Sesi kamera dijeda sementara."
            }
            self?.onInterruption?(true, msg)
        }

        NotificationCenter.default.addObserver(
            forName: .AVCaptureSessionInterruptionEnded,
            object: session,
            queue: .main
        ) { [weak self] _ in
            self?.onInterruption?(false, nil)
        }
    }
}

extension CameraManager: AVCaptureVideoDataOutputSampleBufferDelegate {
    func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer, from connection: AVCaptureConnection) {
        if videoManager.isRecordingTimeLapse {
            videoManager.appendTimeLapseSampleBuffer(sampleBuffer)
        }
        if videoManager.isCapturingPanorama {
            videoManager.appendPanoramaSampleBuffer(sampleBuffer)
        }
        if shouldEmitFilteredPreview, let buffer = CMSampleBufferGetImageBuffer(sampleBuffer) {
            let ci = CIImage(cvPixelBuffer: buffer)
            let processed = ImageProcessingPipeline.shared.process(
                ciImage: ci,
                style: currentStyleConfig,
                filter: currentFilterOption
            )
            let preview = ImageProcessingPipeline.shared.previewFilterUIImage(from: processed)
            onFilteredPreviewFrame?(preview)
        }
    }
}

// MARK: - CameraPreview (UIViewRepresentable)

struct CameraPreview: UIViewRepresentable {
    let session: AVCaptureSession
    var onTapPoint: (CGPoint, CGPoint) -> Void // (viewPoint, devicePoint)
    var onDoubleTap: () -> Void

    final class PreviewUIView: UIView {
        override class var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }
        var previewLayer: AVCaptureVideoPreviewLayer { layer as! AVCaptureVideoPreviewLayer }
    }

    func makeUIView(context: Context) -> PreviewUIView {
        let view = PreviewUIView()
        view.backgroundColor = .black
        view.previewLayer.session = session
        view.previewLayer.videoGravity = .resizeAspectFill

        let tap = UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.handleTap(_:)))
        let doubleTap = UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.handleDoubleTap))
        doubleTap.numberOfTapsRequired = 2
        tap.require(toFail: doubleTap)

        view.addGestureRecognizer(tap)
        view.addGestureRecognizer(doubleTap)
        return view
    }

    func updateUIView(_ uiView: PreviewUIView, context: Context) {
        uiView.previewLayer.session = session
        if let conn = uiView.previewLayer.connection {
            if #available(iOS 17.0, *) {
                if conn.isVideoRotationAngleSupported(90) {
                    conn.videoRotationAngle = 90
                }
            } else if conn.isVideoOrientationSupported {
                conn.videoOrientation = .portrait
            }
        }
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(parent: self)
    }

    final class Coordinator: NSObject {
        let parent: CameraPreview
        init(parent: CameraPreview) { self.parent = parent }

        @objc func handleTap(_ recognizer: UITapGestureRecognizer) {
            guard let view = recognizer.view as? PreviewUIView else { return }
            let location = recognizer.location(in: view)
            let devicePoint = view.previewLayer.captureDevicePointConverted(fromLayerPoint: location)
            parent.onTapPoint(location, devicePoint)
        }

        @objc func handleDoubleTap() {
            parent.onDoubleTap()
        }
    }
}

// MARK: - CameraViewModel

enum ShutterGestureState: Equatable {
    case idle
    case quickTakeRecording
    case quickTakeLocked
    case burstCapturing
    case videoRecording
    case timeLapseRecording
    case panoCapturing
}

@MainActor
final class CameraViewModel: ObservableObject {
    let settings = CameraSettings()
    let manager = CameraManager()

    // Permissions
    @Published var cameraPermissionGranted = false
    @Published var microphonePermissionGranted = false
    @Published var photoLibraryPermissionGranted = false
    @Published var showPermissionPrompt = false

    // Core UI State
    @Published var selectedMode: CameraMode = .photo
    @Published var flashMode: FlashMode = .auto
    @Published var livePhotoMode: LivePhotoMode = .auto
    @Published var nightMode: NightModeOption = .auto
    @Published var aspectRatio: AspectRatioOption = .fourThree
    @Published var timerOption: TimerOption = .off
    @Published var selectedFilter: CameraFilterOption = .original
    @Published var selectedPortraitLighting: PortraitLightingOption = .natural
    @Published var portraitAperture: Double = 2.8
    @Published var selectedVideoRes: VideoResolutionOption = .p4K
    @Published var selectedVideoFPS: VideoFrameRateOption = .fps30
    @Published var actionModeEnabled = false
    @Published var whiteBalanceLocked = false
    @Published var proResEnabled = false

    // Zoom & Hardware Capabilities
    @Published var zoomStops: [ZoomStop] = []
    @Published var currentZoomDisplay: CGFloat = 1.0
    @Published var isMacroActive = false
    @Published var supportsSpatial = false
    @Published var supportsHDR = false
    @Published var supportsProRes = false
    @Published var supportedVideoCombos: [VideoResolutionOption: [VideoFrameRateOption]] = [:]

    // Exposure & Focus
    @Published var exposureBias: Float = 0.0
    @Published var focusPoint: CGPoint?
    @Published var showFocusBox = false
    @Published var levelAngleDegrees: Double = 0.0
    @Published var isDeviceLevel = false

    // Overlays & Sheets
    @Published var showControlsDrawer = false
    @Published var showStylesStudio = false
    @Published var showFilterStrip = false
    @Published var showFormatPicker = false
    @Published var showSettingsSheet = false
    @Published var showGallerySheet = false
    @Published var showStopRecordingAlert = false
    @Published var pendingModeSwitch: CameraMode?

    // Filtered live preview frame (Core Image)
    @Published var filteredPreviewImage: UIImage?

    // Shutter / Recording / Burst / Timer
    @Published var shutterState: ShutterGestureState = .idle
    @Published var shutterFlashAnimation = false
    @Published var recordingSeconds: TimeInterval = 0
    @Published var burstCount = 0
    @Published var countdownRemaining = 0

    // Panorama
    @Published var panoProgress: Double = 0
    @Published var panoPreviewImage: UIImage?

    // Gallery & Alerts
    @Published var latestThumbnail: UIImage?
    @Published var galleryItems: [CapturedMediaItem] = []
    @Published var statusMessage: String?

    private var recordingTimer: Timer?
    private var burstTimer: Timer?
    private var focusHideTask: Task<Void, Never>?
    private var countdownTask: Task<Void, Never>?
    private var pinchBaseZoom: CGFloat = 1.0

    var availableModes: [CameraMode] {
        CameraMode.allCases.filter { mode in
            if mode == .spatial { return supportsSpatial }
            return true
        }
    }

    var isRecordingAny: Bool {
        switch shutterState {
        case .quickTakeRecording, .quickTakeLocked, .videoRecording, .timeLapseRecording, .panoCapturing:
            return true
        default:
            return false
        }
    }

    var formattedRecordingTime: String {
        let total = Int(recordingSeconds)
        let mins = total / 60
        let secs = total % 60
        return String(format: "%02d:%02d", mins, secs)
    }

    var evDisplayString: String {
        String(format: "EV %+.1f", exposureBias)
    }

    var formatBadgeText: String {
        if selectedMode.isVideoBased {
            return "\(selectedVideoRes.rawValue) \(selectedVideoFPS.rawValue)"
        }
        return settings.photoFormat.rawValue
    }

    var formatBadgeSubtext: String {
        if selectedMode.isVideoBased { return proResEnabled ? "PRORES" : "" }
        return settings.photoResolution.label
    }

    init() {
        selectedMode = settings.preserveSettings ? settings.lastUsedMode : settings.defaultMode
        livePhotoMode = settings.defaultLivePhoto
        selectedVideoRes = settings.defaultVideoResolution
        selectedVideoFPS = settings.defaultVideoFPS
        wireCallbacks()
    }

    private func wireCallbacks() {
        manager.onCapabilitiesUpdated = { [weak self] in
            Task { @MainActor in
                guard let self else { return }
                self.zoomStops = self.manager.availableZoomStops
                self.supportsSpatial = self.manager.supportsSpatialVideo
                self.supportsHDR = self.manager.supportsHDRVideo
                self.supportsProRes = self.manager.supportsProRes
                self.supportedVideoCombos = self.manager.supportedVideoCombos
            }
        }

        manager.onZoomChanged = { [weak self] factor, macro in
            Task { @MainActor in
                self?.currentZoomDisplay = factor
                self?.isMacroActive = macro
            }
        }

        manager.onLevelUpdate = { [weak self] deg, level in
            Task { @MainActor in
                self?.levelAngleDegrees = deg
                self?.isDeviceLevel = level
            }
        }

        manager.onSessionError = { [weak self] message in
            Task { @MainActor in
                self?.showToast(message)
            }
        }

        manager.onInterruption = { [weak self] interrupted, msg in
            Task { @MainActor in
                if interrupted, let msg {
                    self?.showToast(msg)
                }
            }
        }

        manager.onFilteredPreviewFrame = { [weak self] img in
            Task { @MainActor in
                self?.filteredPreviewImage = img
            }
        }

        manager.photoManager.onPhotoSaved = { [weak self] thumb, error in
            Task { @MainActor in
                if let error {
                    self?.showToast("Gagal menyimpan foto: \(error.localizedDescription)")
                } else if let thumb {
                    withAnimation(.spring(response: 0.3, dampingFraction: 0.7)) {
                        self?.latestThumbnail = thumb
                    }
                    self?.fetchGalleryItems()
                }
            }
        }

        manager.videoManager.onRecordingStarted = { [weak self] in
            Task { @MainActor in
                self?.startRecordingTimer()
            }
        }

        manager.videoManager.onRecordingFinished = { [weak self] url, error in
            Task { @MainActor in
                self?.stopRecordingTimer()
                if let error {
                    self?.showToast("Rekaman gagal disimpan: \(error.localizedDescription)")
                } else if url != nil {
                    self?.fetchGalleryItems()
                }
                withAnimation(.spring(response: 0.32, dampingFraction: 0.78)) {
                    self?.shutterState = .idle
                }
            }
        }

        manager.videoManager.onPanoramaProgress = { [weak self] progress, image in
            Task { @MainActor in
                self?.panoProgress = progress
                self?.panoPreviewImage = image
            }
        }

        manager.videoManager.onPanoramaFinished = { [weak self] image, error in
            Task { @MainActor in
                self?.shutterState = .idle
                self?.panoProgress = 0
                if let error {
                    self?.showToast("Panorama gagal: \(error.localizedDescription)")
                } else if let image {
                    self?.latestThumbnail = image
                    self?.fetchGalleryItems()
                }
            }
        }
    }

    // MARK: Lifecycle & Permissions

    func checkPermissionsAndStart() async {
        let camStatus = AVCaptureDevice.authorizationStatus(for: .video)
        if camStatus == .notDetermined {
            cameraPermissionGranted = await AVCaptureDevice.requestAccess(for: .video)
        } else {
            cameraPermissionGranted = (camStatus == .authorized)
        }

        let micStatus = AVCaptureDevice.authorizationStatus(for: .audio)
        if micStatus == .notDetermined {
            microphonePermissionGranted = await AVCaptureDevice.requestAccess(for: .audio)
        } else {
            microphonePermissionGranted = (micStatus == .authorized)
        }

        let photoStatus = PHPhotoLibrary.authorizationStatus(for: .readWrite)
        if photoStatus == .notDetermined {
            let newStatus = await PHPhotoLibrary.requestAuthorization(for: .readWrite)
            photoLibraryPermissionGranted = (newStatus == .authorized || newStatus == .limited)
        } else {
            photoLibraryPermissionGranted = (photoStatus == .authorized || photoStatus == .limited)
        }

        if !cameraPermissionGranted {
            showPermissionPrompt = true
            return
        }

        manager.configureAndStart(mode: selectedMode, settings: settings)
        manager.startMotionUpdates()
        syncFilteredPreviewFlag()

        if photoLibraryPermissionGranted {
            fetchGalleryItems()
        }
    }

    func onAppBackground() {
        if isRecordingAny {
            stopActiveCapture()
        }
        manager.stopMotionUpdates()
        manager.stopSession()
    }

    func onAppForeground() {
        guard cameraPermissionGranted else { return }
        manager.configureAndStart(mode: selectedMode, settings: settings)
        manager.startMotionUpdates()
    }

    func openSystemSettings() {
        guard let url = URL(string: UIApplication.openSettingsURLString) else { return }
        UIApplication.shared.open(url)
    }

    // MARK: Mode & Settings Actions

    func selectMode(_ mode: CameraMode) {
        guard mode != selectedMode else { return }
        if isRecordingAny {
            pendingModeSwitch = mode
            showStopRecordingAlert = true
            return
        }
        triggerHaptic(.selection)
        withAnimation(.spring(response: 0.34, dampingFraction: 0.82)) {
            selectedMode = mode
            if settings.preserveSettings {
                settings.lastUsedMode = mode
            }
            if mode != .photo {
                showStylesStudio = false
            }
            showControlsDrawer = false
        }
        manager.reconfigureForMode(
            mode,
            settings: settings,
            videoRes: selectedVideoRes,
            videoFPS: selectedVideoFPS,
            actionMode: actionModeEnabled
        )
        syncFilteredPreviewFlag()
    }

    func confirmStopAndSwitchMode() {
        stopActiveCapture()
        if let next = pendingModeSwitch {
            pendingModeSwitch = nil
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
                self.selectMode(next)
            }
        }
    }

    func syncFilteredPreviewFlag() {
        let shouldFilter = settings.styleConfig.isModified || selectedFilter != .original || showStylesStudio
        manager.currentStyleConfig = settings.styleConfig
        manager.currentFilterOption = selectedFilter
        manager.shouldEmitFilteredPreview = shouldFilter
        if !shouldFilter {
            filteredPreviewImage = nil
        }
    }

    func switchCamera() {
        guard !isRecordingAny else { return }
        triggerHaptic(.medium)
        manager.switchCamera(mode: selectedMode, settings: settings)
    }

    func selectZoom(_ factor: CGFloat) {
        triggerHaptic(.light)
        withAnimation(.spring(response: 0.28, dampingFraction: 0.8)) {
            currentZoomDisplay = factor
        }
        manager.setDisplayZoom(factor, animated: true)
    }

    func beginPinch() {
        pinchBaseZoom = currentZoomDisplay
    }

    func updatePinch(scale: CGFloat) {
        let desired = max(0.5, min(15.0, pinchBaseZoom * scale))
        currentZoomDisplay = desired
        manager.setDisplayZoom(desired, animated: false)
    }

    func handleTapToFocus(viewPoint: CGPoint, devicePoint: CGPoint) {
        focusPoint = viewPoint
        withAnimation(.spring(response: 0.24, dampingFraction: 0.72)) {
            showFocusBox = true
        }
        manager.focusAndExpose(at: devicePoint)
        triggerHaptic(.light)

        focusHideTask?.cancel()
        focusHideTask = Task {
            try? await Task.sleep(nanoseconds: 2_600_000_000)
            guard !Task.isCancelled else { return }
            withAnimation(.easeOut(duration: 0.25)) {
                self.showFocusBox = false
            }
        }
    }

    func updateExposure(_ ev: Float) {
        let clamped = max(-3.0, min(3.0, ev))
        exposureBias = clamped
        manager.setExposureBias(clamped)
    }

    func resetExposure() {
        triggerHaptic(.light)
        updateExposure(0.0)
    }

    func toggleActionMode() {
        actionModeEnabled.toggle()
        triggerHaptic(.light)
        manager.reconfigureForMode(
            selectedMode,
            settings: settings,
            videoRes: selectedVideoRes,
            videoFPS: selectedVideoFPS,
            actionMode: actionModeEnabled
        )
    }

    func toggleWhiteBalanceLock() {
        whiteBalanceLocked.toggle()
        triggerHaptic(.light)
        manager.setWhiteBalanceLocked(whiteBalanceLocked)
    }

    func setVideoFormat(res: VideoResolutionOption, fps: VideoFrameRateOption) {
        selectedVideoRes = res
        selectedVideoFPS = fps
        settings.defaultVideoResolution = res
        settings.defaultVideoFPS = fps
        triggerHaptic(.light)
        manager.reconfigureForMode(
            selectedMode,
            settings: settings,
            videoRes: res,
            videoFPS: fps,
            actionMode: actionModeEnabled
        )
    }

    // MARK: Shutter & Gesture Execution

    func handleShutterTap() {
        switch selectedMode {
        case .photo, .portrait:
            if timerOption != .off {
                startTimerCountdown { [weak self] in self?.performSinglePhotoCapture() }
            } else {
                performSinglePhotoCapture()
            }
        case .video, .sloMo, .cinematic, .spatial:
            if isRecordingAny {
                stopActiveCapture()
            } else {
                startMovieCapture(state: .videoRecording)
            }
        case .timeLapse:
            if shutterState == .timeLapseRecording {
                stopActiveCapture()
            } else {
                startTimeLapseCapture()
            }
        case .pano:
            if shutterState == .panoCapturing {
                manager.videoManager.stopPanorama()
            } else {
                triggerHaptic(.medium)
                shutterState = .panoCapturing
                panoProgress = 0
                panoPreviewImage = nil
                manager.videoManager.startPanorama()
            }
        }
    }

    func startQuickTake() {
        guard (selectedMode == .photo || selectedMode == .portrait), shutterState == .idle else { return }
        startMovieCapture(state: .quickTakeRecording)
    }

    func lockQuickTake() {
        guard shutterState == .quickTakeRecording else { return }
        triggerHaptic(.medium)
        withAnimation(.spring(response: 0.25, dampingFraction: 0.78)) {
            shutterState = .quickTakeLocked
        }
    }

    func releaseQuickTake() {
        if shutterState == .quickTakeRecording {
            stopActiveCapture()
        }
    }

    func startBurstMode() {
        guard (selectedMode == .photo || selectedMode == .portrait), shutterState == .idle else { return }
        triggerHaptic(.medium)
        burstCount = 0
        withAnimation(.spring(response: 0.25, dampingFraction: 0.78)) {
            shutterState = .burstCapturing
        }
        performSinglePhotoCapture()
        burstCount += 1

        burstTimer?.invalidate()
        burstTimer = Timer.scheduledTimer(withTimeInterval: 0.14, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self, self.shutterState == .burstCapturing else { return }
                self.performSinglePhotoCapture()
                self.burstCount += 1
            }
        }
    }

    func stopBurstMode() {
        burstTimer?.invalidate()
        burstTimer = nil
        if shutterState == .burstCapturing {
            withAnimation(.spring(response: 0.25, dampingFraction: 0.8)) {
                shutterState = .idle
            }
            if burstCount > 0 {
                showToast("\(burstCount) foto burst disimpan.")
            }
        }
    }

    func stopActiveCapture() {
        switch shutterState {
        case .quickTakeRecording, .quickTakeLocked, .videoRecording:
            triggerHaptic(.medium)
            manager.videoManager.stopMovieRecording()
        case .timeLapseRecording:
            triggerHaptic(.medium)
            manager.videoManager.stopTimeLapse()
        case .panoCapturing:
            triggerHaptic(.medium)
            manager.videoManager.stopPanorama()
        case .burstCapturing:
            stopBurstMode()
        case .idle:
            break
        }
    }

    private func startTimerCountdown(completion: @escaping () -> Void) {
        countdownTask?.cancel()
        countdownRemaining = timerOption.rawValue
        countdownTask = Task {
            while countdownRemaining > 0 {
                triggerHaptic(.light)
                try? await Task.sleep(nanoseconds: 1_000_000_000)
                guard !Task.isCancelled else { return }
                countdownRemaining -= 1
            }
            completion()
        }
    }

    private func performSinglePhotoCapture() {
        triggerHaptic(.light)
        shutterFlashAnimation = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
            self.shutterFlashAnimation = false
        }

        manager.photoManager.capturePhoto(
            flashMode: flashMode,
            livePhotoMode: livePhotoMode,
            format: settings.photoFormat,
            style: settings.styleConfig,
            filter: selectedFilter,
            aspectRatio: aspectRatio,
            isPortrait: selectedMode == .portrait,
            aperture: portraitAperture,
            lighting: selectedPortraitLighting,
            isFrontCamera: manager.currentPosition == .front,
            mirrorFront: settings.mirrorFrontCamera,
            playSound: settings.shutterSound
        )
    }

    private func startMovieCapture(state: ShutterGestureState) {
        triggerHaptic(.medium)
        withAnimation(.spring(response: 0.28, dampingFraction: 0.78)) {
            shutterState = state
        }
        manager.videoManager.startMovieRecording(
            mirrorFront: settings.mirrorFrontCamera,
            isFrontCamera: manager.currentPosition == .front
        )
    }

    private func startTimeLapseCapture() {
        do {
            try manager.videoManager.startTimeLapse()
            triggerHaptic(.medium)
            withAnimation(.spring(response: 0.28, dampingFraction: 0.78)) {
                shutterState = .timeLapseRecording
            }
        } catch {
            showToast("Time-Lapse gagal dimulai: \(error.localizedDescription)")
        }
    }

    private func startRecordingTimer() {
        recordingSeconds = 0
        recordingTimer?.invalidate()
        recordingTimer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.recordingSeconds += 0.5
            }
        }
    }

    private func stopRecordingTimer() {
        recordingTimer?.invalidate()
        recordingTimer = nil
    }

    // MARK: Photos Library

    func fetchGalleryItems() {
        guard photoLibraryPermissionGranted else { return }
        let options = PHFetchOptions()
        options.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: false)]
        options.fetchLimit = 60
        let results = PHAsset.fetchAssets(with: options)

        var items: [CapturedMediaItem] = []
        results.enumerateObjects { asset, _, _ in
            items.append(CapturedMediaItem(
                id: asset.localIdentifier,
                creationDate: asset.creationDate ?? Date(),
                mediaType: asset.mediaType,
                duration: asset.duration,
                pixelWidth: asset.pixelWidth,
                pixelHeight: asset.pixelHeight,
                asset: asset
            ))
        }
        self.galleryItems = items

        if let first = items.first {
            let mgr = PHImageManager.default()
            let reqOptions = PHImageRequestOptions()
            reqOptions.deliveryMode = .opportunistic
            reqOptions.resizeMode = .fast
            mgr.requestImage(for: first.asset, targetSize: CGSize(width: 120, height: 120), contentMode: .aspectFill, options: reqOptions) { [weak self] img, _ in
                Task { @MainActor in
                    if let img { self?.latestThumbnail = img }
                }
            }
        }
    }

    func deleteAsset(_ item: CapturedMediaItem) {
        PHPhotoLibrary.shared().performChanges({
            PHAssetChangeRequest.deleteAssets([item.asset] as NSArray)
        }) { [weak self] success, err in
            Task { @MainActor in
                if success {
                    self?.fetchGalleryItems()
                } else if let err {
                    self?.showToast("Gagal menghapus: \(err.localizedDescription)")
                }
            }
        }
    }

    // MARK: Helpers

    func triggerHaptic(_ style: HapticKind) {
        guard settings.hapticFeedback else { return }
        switch style {
        case .light: UIImpactFeedbackGenerator(style: .light).impactOccurred()
        case .medium: UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        case .selection: UISelectionFeedbackGenerator().selectionChanged()
        }
    }

    func showToast(_ message: String) {
        withAnimation(.easeInOut(duration: 0.25)) {
            statusMessage = message
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.8) {
            withAnimation(.easeOut(duration: 0.25)) {
                if self.statusMessage == message { self.statusMessage = nil }
            }
        }
    }

    enum HapticKind { case light, medium, selection }
}

// MARK: - CameraMainView

struct CameraMainView: View {
    @StateObject private var vm = CameraViewModel()
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            if vm.showPermissionPrompt {
                PermissionsView(
                    cameraGranted: vm.cameraPermissionGranted,
                    micGranted: vm.microphonePermissionGranted,
                    photoGranted: vm.photoLibraryPermissionGranted,
                    onOpenSettings: { vm.openSystemSettings() }
                )
            } else {
                cameraContent
            }

            if let toast = vm.statusMessage {
                VStack {
                    Text(toast)
                        .font(.system(size: 13, weight: .medium))
                        .foregroundColor(.white)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8)
                        .background(Capsule().fill(Color.black.opacity(0.8)))
                        .padding(.top, 56)
                    Spacer()
                }
                .transition(.opacity.combined(with: .move(edge: .top)))
                .zIndex(99)
            }
        }
        .task {
            await vm.checkPermissionsAndStart()
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .background { vm.onAppBackground() }
            else if phase == .active { vm.onAppForeground() }
        }
        .sheet(isPresented: $vm.showSettingsSheet) {
            CameraSettingsView(settings: vm.settings, vm: vm)
        }
        .sheet(isPresented: $vm.showGallerySheet) {
            PhotoLibraryView(vm: vm)
        }
        .alert("Hentikan Rekaman?", isPresented: $vm.showStopRecordingAlert) {
            Button("Batal", role: .cancel) { vm.pendingModeSwitch = nil }
            Button("Hentikan & Pindah", role: .destructive) { vm.confirmStopAndSwitchMode() }
        } message: {
            Text("Pindah mode akan menghentikan perekaman saat ini.")
        }
    }

    private var cameraContent: some View {
        VStack(spacing: 0) {
            // TOP BAR (Matches reference: EV 0.3 left, green dot center, Grid toggle right)
            topStatusBar
                .padding(.horizontal, 18)
                .padding(.top, 8)
                .padding(.bottom, 10)

            // FORMAT & CONTROLS ROW (Matches reference: JPEG 24 pill left, 6-dot controls right)
            if vm.showStylesStudio {
                stylesTopReadoutBar
                    .padding(.horizontal, 16)
                    .padding(.bottom, 10)
            } else {
                formatAndControlsRow
                    .padding(.horizontal, 16)
                    .padding(.bottom, 10)
            }

            // CAMERA PREVIEW AREA
            ZStack {
                previewContainer

                if vm.showControlsDrawer {
                    VStack {
                        Spacer()
                        CameraControlsDrawer(vm: vm)
                            .padding(.horizontal, 14)
                            .padding(.bottom, 14)
                    }
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                }

                if vm.countdownRemaining > 0 {
                    Text("\(vm.countdownRemaining)")
                        .font(.system(size: 84, weight: .bold, design: .rounded))
                        .foregroundColor(.white)
                        .shadow(color: .black.opacity(0.6), radius: 12)
                        .transition(.scale.combined(with: .opacity))
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            // SHUTTER + BOTTOM BAR OR STYLES STUDIO PAD
            if vm.showStylesStudio {
                PhotographicStylesStudioBar(vm: vm, settings: vm.settings)
                    .padding(.top, 12)
                    .padding(.bottom, 16)
            } else {
                VStack(spacing: 14) {
                    if vm.showFilterStrip && (vm.selectedMode == .photo || vm.selectedMode == .portrait) {
                        filterStrip
                    }

                    if vm.selectedMode == .portrait {
                        portraitControlsStrip
                    }

                    shutterArea
                        .padding(.top, 6)

                    bottomBar
                        .padding(.horizontal, 22)
                        .padding(.bottom, 10)
                }
                .background(Color.black)
            }
        }
    }

    // MARK: Top Status Bar

    private var topStatusBar: some View {
        HStack {
            // Exposure EV indicator / Reset
            if vm.isRecordingAny {
                HStack(spacing: 6) {
                    Circle()
                        .fill(Color.red)
                        .frame(width: 8, height: 8)
                    Text(vm.formattedRecordingTime)
                        .font(.system(size: 14, weight: .semibold, design: .monospaced))
                        .foregroundColor(.white)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 4)
                .background(Capsule().fill(Color.red.opacity(0.28)))
            } else {
                Button {
                    vm.resetExposure()
                } label: {
                    HStack(spacing: 2) {
                        Text("EV")
                            .font(.system(size: 9, weight: .bold))
                            .opacity(0.8)
                        Text(String(format: "%.1f", vm.exposureBias))
                            .font(.system(size: 14, weight: .semibold, design: .rounded))
                    }
                    .foregroundColor(abs(vm.exposureBias) > 0.05 ? .yellow : .white)
                }
            }

            Spacer()

            // Green hardware camera active indicator
            Circle()
                .fill(Color.green)
                .frame(width: 7, height: 7)

            Spacer()

            // Grid / Settings quick cluster
            HStack(spacing: 14) {
                Button {
                    vm.triggerHaptic(.light)
                    withAnimation(.easeInOut(duration: 0.2)) {
                        vm.settings.showGrid.toggle()
                    }
                } label: {
                    Image(systemName: "circle.grid.3x3.fill")
                        .font(.system(size: 15, weight: .medium))
                        .foregroundColor(vm.settings.showGrid ? .yellow : .white.opacity(0.7))
                }

                Button {
                    vm.triggerHaptic(.light)
                    vm.showSettingsSheet = true
                } label: {
                    Image(systemName: "gearshape")
                        .font(.system(size: 15, weight: .medium))
                        .foregroundColor(.white.opacity(0.85))
                }
            }
        }
    }

    // MARK: Format Pill & Controls Button Row

    private var formatAndControlsRow: some View {
        HStack(spacing: 10) {
            // Tappable format + resolution pill (HEIF 24 / JPEG 24 / RAW)
            Button {
                vm.triggerHaptic(.light)
                withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) {
                    vm.showFormatPicker.toggle()
                }
            } label: {
                HStack(spacing: 3) {
                    Text(vm.formatBadgeText)
                        .font(.system(size: 13, weight: .semibold))
                    if !vm.formatBadgeSubtext.isEmpty {
                        Text(vm.formatBadgeSubtext)
                            .font(.system(size: 10, weight: .medium))
                            .opacity(0.75)
                    }
                }
                .foregroundColor(.white)
                .padding(.horizontal, 12)
                .padding(.vertical, 7)
                .background(Capsule().fill(Color.white.opacity(0.14)))
            }
            .popover(isPresented: $vm.showFormatPicker) {
                formatPopoverContent
                    .presentationCompactAdaptation(.popover)
            }

            Spacer()

            // Quick status icons (Flash, Live, Night)
            if vm.selectedMode == .photo || vm.selectedMode == .portrait {
                Button {
                    vm.triggerHaptic(.light)
                    let all = FlashMode.allCases
                    let idx = (all.firstIndex(of: vm.flashMode) ?? 0 + 1) % all.count
                    vm.flashMode = all[idx]
                } label: {
                    Image(systemName: vm.flashMode.icon)
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundColor(vm.flashMode == .on ? .yellow : .white.opacity(0.85))
                        .frame(width: 32, height: 32)
                        .background(Circle().fill(Color.white.opacity(vm.flashMode == .on ? 0.22 : 0.12)))
                }

                if vm.selectedMode == .photo {
                    Button {
                        vm.triggerHaptic(.light)
                        let all = LivePhotoMode.allCases
                        let idx = (all.firstIndex(of: vm.livePhotoMode) ?? 0 + 1) % all.count
                        vm.livePhotoMode = all[idx]
                    } label: {
                        Image(systemName: vm.livePhotoMode.icon)
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundColor(vm.livePhotoMode == .on ? .yellow : .white.opacity(0.85))
                            .frame(width: 32, height: 32)
                            .background(Circle().fill(Color.white.opacity(vm.livePhotoMode == .on ? 0.22 : 0.12)))
                    }
                }
            }

            // Camera Controls toggle button (6-dot grid style matching reference)
            Button {
                vm.triggerHaptic(.light)
                withAnimation(.spring(response: 0.34, dampingFraction: 0.8)) {
                    vm.showControlsDrawer.toggle()
                }
            } label: {
                Image(systemName: vm.showControlsDrawer ? "xmark" : "circle.grid.2x3.fill")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(vm.showControlsDrawer ? .yellow : .white)
                    .frame(width: 34, height: 34)
                    .background(Circle().fill(Color.white.opacity(vm.showControlsDrawer ? 0.25 : 0.15)))
            }
        }
    }

    private var formatPopoverContent: some View {
        VStack(alignment: .leading, spacing: 14) {
            if vm.selectedMode.isVideoBased {
                Text("Resolusi & FPS Video")
                    .font(.headline)
                    .foregroundColor(.white)
                ForEach(VideoResolutionOption.allCases) { res in
                    let fpsList = vm.supportedVideoCombos[res] ?? [.fps24, .fps30, .fps60]
                    VStack(alignment: .leading, spacing: 6) {
                        Text(res.rawValue)
                            .font(.subheadline.bold())
                            .foregroundColor(.secondary)
                        HStack {
                            ForEach(fpsList) { fps in
                                Button {
                                    vm.setVideoFormat(res: res, fps: fps)
                                } label: {
                                    Text("\(fps.rawValue) fps")
                                        .font(.caption.bold())
                                        .padding(.horizontal, 10)
                                        .padding(.vertical, 6)
                                        .background(Capsule().fill(vm.selectedVideoRes == res && vm.selectedVideoFPS == fps ? Color.yellow : Color.white.opacity(0.15)))
                                        .foregroundColor(vm.selectedVideoRes == res && vm.selectedVideoFPS == fps ? .black : .white)
                                }
                            }
                        }
                    }
                }
            } else {
                Text("Format & Resolusi Foto")
                    .font(.headline)
                    .foregroundColor(.white)
                HStack {
                    ForEach(PhotoFormatOption.allCases) { fmt in
                        if fmt != .raw || vm.manager.photoManager.isRawSupported {
                            Button {
                                vm.settings.photoFormat = fmt
                                vm.triggerHaptic(.light)
                            } label: {
                                Text(fmt.rawValue)
                                    .font(.caption.bold())
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 7)
                                    .background(Capsule().fill(vm.settings.photoFormat == fmt ? Color.yellow : Color.white.opacity(0.15)))
                                    .foregroundColor(vm.settings.photoFormat == fmt ? .black : .white)
                            }
                        }
                    }
                }
                HStack {
                    ForEach(PhotoResolutionOption.allCases) { res in
                        Button {
                            vm.settings.photoResolution = res
                            vm.triggerHaptic(.light)
                        } label: {
                            Text(res.displayName)
                                .font(.caption.bold())
                                .padding(.horizontal, 12)
                                .padding(.vertical, 7)
                                .background(Capsule().fill(vm.settings.photoResolution == res ? Color.yellow : Color.white.opacity(0.15)))
                                .foregroundColor(vm.settings.photoResolution == res ? .black : .white)
                        }
                    }
                }
            }
        }
        .padding()
        .background(Color(white: 0.12))
    }

    private var stylesTopReadoutBar: some View {
        HStack(spacing: 12) {
            Text("TONE \(Int(vm.settings.styleConfig.tone))")
            Text("COLOR \(Int(vm.settings.styleConfig.color))")
            Text("PALETTE \(Int(vm.settings.styleConfig.intensity))")
        }
        .font(.system(size: 11, weight: .bold, design: .monospaced))
        .foregroundColor(.white)
        .padding(.horizontal, 14)
        .padding(.vertical, 7)
        .background(Capsule().fill(Color.white.opacity(0.14)))
    }

    // MARK: Live Preview Container

    private var previewContainer: some View {
        GeometryReader { geo in
            ZStack {
                CameraPreview(
                    session: vm.manager.session,
                    onTapPoint: { viewPt, devPt in
                        vm.handleTapToFocus(viewPoint: viewPt, devicePoint: devPt)
                    },
                    onDoubleTap: {
                        vm.switchCamera()
                    }
                )
                .gesture(
                    MagnificationGesture()
                        .onChanged { scale in
                            if scale == 1.0 { vm.beginPinch() }
                            vm.updatePinch(scale: scale)
                        }
                        .onEnded { _ in
                            vm.beginPinch()
                        }
                )

                // Real-time Core Image overlay when Photographic Style or Filter is active
                if let filtered = vm.filteredPreviewImage {
                    Image(uiImage: filtered)
                        .resizable()
                        .scaledToFill()
                        .frame(width: geo.size.width, height: geo.size.height)
                        .clipped()
                        .allowsHitTesting(false)
                }

                // Shutter flash pulse
                if vm.shutterFlashAnimation {
                    Color.black.opacity(0.85)
                        .allowsHitTesting(false)
                }

                // Rule of thirds Grid
                if vm.settings.showGrid {
                    GridOverlayView()
                        .allowsHitTesting(false)
                }

                // Horizon level line (yellow when level)
                if vm.settings.showLevel {
                    Rectangle()
                        .fill(vm.isDeviceLevel ? Color.yellow : Color.white.opacity(0.45))
                        .frame(width: vm.isDeviceLevel ? 140 : 72, height: vm.isDeviceLevel ? 1.8 : 1.0)
                        .rotationEffect(.degrees(vm.levelAngleDegrees))
                        .animation(.easeOut(duration: 0.08), value: vm.levelAngleDegrees)
                        .allowsHitTesting(false)
                }

                // Panorama live guidance overlay
                if vm.selectedMode == .pano {
                    PanoramaOverlayView(
                        isCapturing: vm.shutterState == .panoCapturing,
                        progress: vm.panoProgress,
                        preview: vm.panoPreviewImage
                    )
                }

                // Tap-to-Focus Box + vertical EV slider
                if vm.showFocusBox, let pt = vm.focusPoint {
                    FocusExposureBox(ev: $vm.exposureBias) { newEV in
                        vm.updateExposure(newEV)
                    }
                    .position(
                        x: max(56, min(geo.size.width - 56, pt.x)),
                        y: max(56, min(geo.size.height - 56, pt.y))
                    )
                    .transition(.scale(scale: 1.15).combined(with: .opacity))
                }

                // Macro transition badge
                if vm.isMacroActive && vm.settings.macroControlEnabled {
                    VStack {
                        HStack {
                            Label("Macro", systemImage: "camera.macro")
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundColor(.black)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 5)
                                .background(Capsule().fill(Color.yellow))
                                .padding(12)
                            Spacer()
                        }
                        Spacer()
                    }
                }

                // Floating Zoom Selector at bottom of preview (Matches reference)
                if !vm.showControlsDrawer && vm.selectedMode != .pano {
                    VStack {
                        Spacer()
                        ZoomSelectorBar(
                            stops: vm.zoomStops,
                            currentZoom: vm.currentZoomDisplay,
                            showLabels: vm.settings.showZoomLabels,
                            onSelect: { vm.selectZoom($0) }
                        )
                        .padding(.bottom, 14)
                    }
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: vm.showStylesStudio ? 24 : 10, style: .continuous))
        }
    }

    // MARK: Filter Strip

    private var filterStrip: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 10) {
                ForEach(CameraFilterOption.allCases) { f in
                    Button {
                        vm.triggerHaptic(.light)
                        vm.selectedFilter = f
                        vm.syncFilteredPreviewFlag()
                    } label: {
                        Text(f.rawValue)
                            .font(.system(size: 11, weight: vm.selectedFilter == f ? .bold : .medium))
                            .foregroundColor(vm.selectedFilter == f ? .black : .white)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                            .background(Capsule().fill(vm.selectedFilter == f ? Color.yellow : Color.white.opacity(0.14)))
                    }
                }
            }
            .padding(.horizontal, 16)
        }
    }

    // MARK: Portrait Lighting & Aperture Controls

    private var portraitControlsStrip: some View {
        VStack(spacing: 8) {
            HStack(spacing: 12) {
                ForEach(PortraitLightingOption.allCases) { light in
                    Button {
                        vm.triggerHaptic(.light)
                        vm.selectedPortraitLighting = light
                    } label: {
                        VStack(spacing: 3) {
                            Image(systemName: light.icon)
                                .font(.system(size: 16))
                            Text(light.shortLabel)
                                .font(.system(size: 8, weight: .bold))
                        }
                        .foregroundColor(vm.selectedPortraitLighting == light ? .yellow : .white.opacity(0.75))
                    }
                }
            }

            HStack(spacing: 10) {
                Text("ƒ/\(String(format: "%.1f", vm.portraitAperture))")
                    .font(.system(size: 11, weight: .bold, design: .monospaced))
                    .foregroundColor(.yellow)
                    .frame(width: 44)
                Slider(value: $vm.portraitAperture, in: 1.4...16.0, step: 0.1)
                    .tint(.yellow)
            }
            .padding(.horizontal, 28)
        }
    }

    // MARK: Shutter Area (Tap / QuickTake LongPress / Drag Right Lock / Drag Left Burst)

    private var shutterArea: some View {
        ZStack {
            if vm.shutterState == .burstCapturing {
                HStack {
                    Text("\(vm.burstCount)")
                        .font(.system(size: 18, weight: .bold, design: .rounded))
                        .foregroundColor(.black)
                        .frame(width: 44, height: 44)
                        .background(Circle().fill(Color.yellow))
                        .padding(.leading, 32)
                    Spacer()
                }
                .transition(.scale.combined(with: .opacity))
            }

            if vm.shutterState == .quickTakeRecording {
                HStack {
                    Spacer()
                    Image(systemName: "lock.fill")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundColor(.white)
                        .frame(width: 46, height: 46)
                        .background(Circle().fill(Color.white.opacity(0.18)))
                        .padding(.trailing, 32)
                }
                .transition(.scale.combined(with: .opacity))
            }

            ShutterButtonView(
                mode: vm.selectedMode,
                state: vm.shutterState,
                onTap: { vm.handleShutterTap() },
                onQuickTakeStart: { vm.startQuickTake() },
                onQuickTakeLock: { vm.lockQuickTake() },
                onQuickTakeRelease: { vm.releaseQuickTake() },
                onBurstStart: { vm.startBurstMode() },
                onBurstEnd: { vm.stopBurstMode() }
            )
        }
        .frame(height: 82)
    }

    // MARK: Bottom Bar (Gallery left, Pill Mode Selector center, Camera Switch right)

    private var bottomBar: some View {
        HStack(spacing: 14) {
            // Gallery Thumbnail
            Button {
                vm.triggerHaptic(.light)
                vm.fetchGalleryItems()
                vm.showGallerySheet = true
            } label: {
                Group {
                    if let thumb = vm.latestThumbnail {
                        Image(uiImage: thumb)
                            .resizable()
                            .scaledToFill()
                    } else {
                        Image(systemName: "photo.on.rectangle")
                            .font(.system(size: 18))
                            .foregroundColor(.white.opacity(0.8))
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                            .background(Color.white.opacity(0.14))
                    }
                }
                .frame(width: 48, height: 48)
                .clipShape(Circle())
                .overlay(Circle().stroke(Color.white.opacity(0.25), lineWidth: 1))
            }

            // Rounded pill mode selector matching reference aesthetic
            ModeSelectorPillView(
                modes: vm.availableModes,
                selected: vm.selectedMode,
                onSelect: { vm.selectMode($0) }
            )

            // Camera Switch Button
            Button {
                vm.switchCamera()
            } label: {
                Image(systemName: "arrow.triangle.2.circlepath")
                    .font(.system(size: 19, weight: .semibold))
                    .foregroundColor(.white)
                    .frame(width: 48, height: 48)
                    .background(Circle().fill(Color.white.opacity(0.14)))
            }
            .disabled(vm.isRecordingAny)
            .opacity(vm.isRecordingAny ? 0.35 : 1.0)
        }
    }
}

// MARK: - Supporting Views

struct GridOverlayView: View {
    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width
            let h = geo.size.height
            Path { path in
                path.move(to: CGPoint(x: w / 3, y: 0))
                path.addLine(to: CGPoint(x: w / 3, y: h))
                path.move(to: CGPoint(x: (w / 3) * 2, y: 0))
                path.addLine(to: CGPoint(x: (w / 3) * 2, y: h))
                path.move(to: CGPoint(x: 0, y: h / 3))
                path.addLine(to: CGPoint(x: w, y: h / 3))
                path.move(to: CGPoint(x: 0, y: (h / 3) * 2))
                path.addLine(to: CGPoint(x: w, y: (h / 3) * 2))
            }
            .stroke(Color.white.opacity(0.32), lineWidth: 0.6)
        }
    }
}

struct FocusExposureBox: View {
    @Binding var ev: Float
    var onChangeEV: (Float) -> Void

    var body: some View {
        HStack(spacing: 10) {
            Rectangle()
                .stroke(Color.yellow, lineWidth: 1.5)
                .frame(width: 72, height: 72)

            VStack(spacing: 4) {
                Image(systemName: "sun.max.fill")
                    .font(.system(size: 12))
                    .foregroundColor(.yellow)
                GeometryReader { g in
                    ZStack(alignment: .center) {
                        Rectangle()
                            .fill(Color.yellow.opacity(0.35))
                            .frame(width: 1.5)
                        Circle()
                            .fill(Color.yellow)
                            .frame(width: 9, height: 9)
                            .offset(y: -CGFloat(ev / 3.0) * (g.size.height / 2 - 6))
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .gesture(
                        DragGesture(minimumDistance: 2)
                            .onChanged { val in
                                let normalized = Float(-val.translation.height / 45.0)
                                let next = max(-3.0, min(3.0, normalized))
                                ev = next
                                onChangeEV(next)
                            }
                    )
                }
                .frame(width: 24, height: 68)
            }
        }
    }
}

struct ZoomSelectorBar: View {
    let stops: [ZoomStop]
    let currentZoom: CGFloat
    let showLabels: Bool
    var onSelect: (CGFloat) -> Void

    private var activeStopFactor: CGFloat {
        stops.min(by: { abs($0.factor - currentZoom) < abs($1.factor - currentZoom) })?.factor ?? 1.0
    }

    var body: some View {
        HStack(spacing: 8) {
            ForEach(stops) { stop in
                let isSelected = abs(stop.factor - activeStopFactor) < 0.15
                Button {
                    onSelect(stop.factor)
                } label: {
                    Text(isSelected ? "\(String(format: currentZoom == floor(currentZoom) ? "%.0f" : "%.1f", currentZoom))x" : stop.label)
                        .font(.system(size: isSelected ? 13 : 11, weight: .bold, design: .rounded))
                        .foregroundColor(isSelected ? .yellow : .white)
                        .frame(width: isSelected ? 38 : 30, height: isSelected ? 38 : 30)
                        .background(Circle().fill(Color.black.opacity(isSelected ? 0.65 : 0.4)))
                        .overlay(
                            Circle().stroke(isSelected ? Color.yellow.opacity(0.45) : Color.clear, lineWidth: 1)
                        )
                }
                .accessibilityLabel("Zoom \(stop.label)\(stop.isOptical ? " optical" : " digital")")
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 5)
        .background(Capsule().fill(Color.black.opacity(0.32)))
        .gesture(
            DragGesture(minimumDistance: 8)
                .onChanged { value in
                    let delta = value.translation.width / 80.0
                    let target = max(0.5, min(10.0, currentZoom + delta))
                    onSelect(target)
                }
        )
    }
}

struct ModeSelectorPillView: View {
    let modes: [CameraMode]
    let selected: CameraMode
    var onSelect: (CameraMode) -> Void

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 14) {
                    ForEach(modes) { mode in
                        let isActive = mode == selected
                        Button {
                            onSelect(mode)
                        } label: {
                            Text(mode.displayTitle)
                                .font(.system(size: 12, weight: isActive ? .bold : .semibold))
                                .tracking(0.5)
                                .foregroundColor(isActive ? .yellow : .white.opacity(0.75))
                                .padding(.horizontal, isActive ? 12 : 4)
                                .padding(.vertical, 6)
                                .background(
                                    Capsule().fill(isActive ? Color.white.opacity(0.14) : Color.clear)
                                )
                        }
                        .id(mode.id)
                    }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 5)
            }
            .background(Capsule().fill(Color.white.opacity(0.09)))
            .onChange(of: selected) { _, newMode in
                withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) {
                    proxy.scrollTo(newMode.id, anchor: .center)
                }
            }
            .onAppear {
                proxy.scrollTo(selected.id, anchor: .center)
            }
        }
    }
}

struct ShutterButtonView: View {
    let mode: CameraMode
    let state: ShutterGestureState
    var onTap: () -> Void
    var onQuickTakeStart: () -> Void
    var onQuickTakeLock: () -> Void
    var onQuickTakeRelease: () -> Void
    var onBurstStart: () -> Void
    var onBurstEnd: () -> Void

    @State private var isPressed = false
    @State private var longPressFired = false
    @State private var dragLocked = false
    @State private var dragBursting = false
    @State private var dragOffsetX: CGFloat = 0

    private var isRedInner: Bool {
        if mode.isVideoBased { return true }
        return state == .quickTakeRecording || state == .quickTakeLocked
    }

    private var isStopSquare: Bool {
        switch state {
        case .videoRecording, .quickTakeLocked, .timeLapseRecording, .panoCapturing:
            return true
        default:
            return false
        }
    }

    var body: some View {
        ZStack {
            // Outer dark gray ring matching reference screenshot
            Circle()
                .stroke(Color.white.opacity(0.28), lineWidth: 4.5)
                .frame(width: 76, height: 76)
                .background(Circle().fill(Color.white.opacity(0.08)))

            // Inner circle / red stop square
            Group {
                if isStopSquare {
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(Color.red)
                        .frame(width: 30, height: 30)
                } else {
                    Circle()
                        .fill(isRedInner ? Color.red : Color.white)
                        .frame(width: isPressed ? 54 : 62, height: isPressed ? 54 : 62)
                }
            }
            .offset(x: max(-46, min(46, dragOffsetX)))
        }
        .animation(.spring(response: 0.24, dampingFraction: 0.72), value: isPressed)
        .animation(.spring(response: 0.28, dampingFraction: 0.75), value: isStopSquare)
        .animation(.spring(response: 0.28, dampingFraction: 0.75), value: isRedInner)
        .contentShape(Circle())
        .onTapGesture {
            guard !longPressFired && !dragBursting else { return }
            onTap()
        }
        .simultaneousGesture(
            LongPressGesture(minimumDuration: 0.35)
                .onChanged { _ in
                    isPressed = true
                }
                .onEnded { _ in
                    guard mode == .photo || mode == .portrait else {
                        isPressed = false
                        return
                    }
                    longPressFired = true
                    onQuickTakeStart()
                }
        )
        .simultaneousGesture(
            DragGesture(minimumDistance: 0)
                .onChanged { value in
                    isPressed = true
                    if mode == .photo || mode == .portrait {
                        let dx = value.translation.width
                        dragOffsetX = dx

                        if dx > 52 && !dragLocked && longPressFired {
                            dragLocked = true
                            onQuickTakeLock()
                        } else if dx < -48 && !dragBursting && state != .quickTakeRecording {
                            dragBursting = true
                            longPressFired = true
                            onBurstStart()
                        }
                    }
                }
                .onEnded { _ in
                    isPressed = false
                    dragOffsetX = 0
                    if dragBursting {
                        dragBursting = false
                        onBurstEnd()
                    } else if longPressFired && !dragLocked {
                        onQuickTakeRelease()
                    }
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) {
                        longPressFired = false
                        dragLocked = false
                    }
                }
        )
    }
}

// MARK: - CameraControlsDrawer (Matches reference 2x3 translucent circular button sheet)

struct CameraControlsDrawer: View {
    @ObservedObject var vm: CameraViewModel

    private let columns = [
        GridItem(.flexible()),
        GridItem(.flexible()),
        GridItem(.flexible())
    ]

    var body: some View {
        VStack(spacing: 12) {
            if vm.selectedMode.isVideoBased {
                LazyVGrid(columns: columns, spacing: 14) {
                    controlCircle(icon: vm.flashMode.icon, label: "FLASH", isActive: vm.flashMode == .on) {
                        let all = FlashMode.allCases
                        vm.flashMode = all[((all.firstIndex(of: vm.flashMode) ?? 0) + 1) % all.count]
                    }
                    controlCircle(icon: "plusminus", label: "EXPOSURE", isActive: abs(vm.exposureBias) > 0.05) {
                        vm.updateExposure(vm.exposureBias == 0 ? 0.7 : 0.0)
                    }
                    controlCircle(icon: "4k.tv", label: vm.selectedVideoRes.rawValue, isActive: vm.selectedVideoRes == .p4K) {
                        let next: VideoResolutionOption = vm.selectedVideoRes == .p4K ? .p1080 : .p4K
                        vm.setVideoFormat(res: next, fps: vm.selectedVideoFPS)
                    }
                    controlCircle(icon: "speedometer", label: "\(vm.selectedVideoFPS.rawValue) FPS", isActive: vm.selectedVideoFPS.rawValue >= 60) {
                        let fpsList = vm.supportedVideoCombos[vm.selectedVideoRes] ?? [.fps24, .fps30, .fps60]
                        let idx = ((fpsList.firstIndex(of: vm.selectedVideoFPS) ?? 0) + 1) % fpsList.count
                        vm.setVideoFormat(res: vm.selectedVideoRes, fps: fpsList[idx])
                    }
                    controlCircle(icon: "figure.run", label: "ACTION", isActive: vm.actionModeEnabled) {
                        vm.toggleActionMode()
                    }
                    controlCircle(icon: vm.settings.audioRecordingEnabled ? "mic.fill" : "mic.slash.fill", label: "AUDIO", isActive: vm.settings.audioRecordingEnabled) {
                        vm.settings.audioRecordingEnabled.toggle()
                        vm.manager.setAudioEnabled(vm.settings.audioRecordingEnabled)
                    }
                    controlCircle(icon: "thermometer.medium", label: "WB LOCK", isActive: vm.whiteBalanceLocked) {
                        vm.toggleWhiteBalanceLock()
                    }
                    if vm.supportsProRes {
                        controlCircle(icon: "film.stack", label: "PRORES", isActive: vm.proResEnabled) {
                            vm.proResEnabled.toggle()
                        }
                    }
                }
            } else {
                LazyVGrid(columns: columns, spacing: 14) {
                    controlCircle(icon: vm.flashMode.icon, label: "FLASH", isActive: vm.flashMode == .on) {
                        let all = FlashMode.allCases
                        vm.flashMode = all[((all.firstIndex(of: vm.flashMode) ?? 0) + 1) % all.count]
                    }
                    controlCircle(icon: vm.livePhotoMode.icon, label: "LIVE", isActive: vm.livePhotoMode == .on) {
                        let all = LivePhotoMode.allCases
                        vm.livePhotoMode = all[((all.firstIndex(of: vm.livePhotoMode) ?? 0) + 1) % all.count]
                    }
                    controlCircle(icon: "timer", label: vm.timerOption == .off ? "TIMER" : vm.timerOption.label, isActive: vm.timerOption != .off) {
                        let all = TimerOption.allCases
                        vm.timerOption = all[((all.firstIndex(of: vm.timerOption) ?? 0) + 1) % all.count]
                    }
                    controlCircle(icon: "plusminus", label: "EXPOSURE", isActive: abs(vm.exposureBias) > 0.05) {
                        vm.updateExposure(vm.exposureBias == 0 ? 0.3 : (vm.exposureBias > 0 ? -0.7 : 0.0))
                    }
                    controlCircle(icon: "circle.dotted.circle", label: "STYLES", isActive: vm.settings.styleConfig.isModified) {
                        vm.showControlsDrawer = false
                        withAnimation(.spring(response: 0.34, dampingFraction: 0.8)) {
                            vm.showStylesStudio = true
                        }
                        vm.syncFilteredPreviewFlag()
                    }
                    controlCircle(icon: "aspectratio", label: vm.aspectRatio.rawValue, isActive: vm.aspectRatio != .fourThree) {
                        let all = AspectRatioOption.allCases
                        vm.aspectRatio = all[((all.firstIndex(of: vm.aspectRatio) ?? 0) + 1) % all.count]
                    }
                    controlCircle(icon: "camera.filters", label: "FILTER", isActive: vm.selectedFilter != .original) {
                        vm.showControlsDrawer = false
                        withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) {
                            vm.showFilterStrip.toggle()
                        }
                    }
                    controlCircle(icon: "moon.stars", label: "NIGHT", isActive: vm.nightMode == .on) {
                        let all = NightModeOption.allCases
                        vm.nightMode = all[((all.firstIndex(of: vm.nightMode) ?? 0) + 1) % all.count]
                    }
                    controlCircle(icon: "camera.macro", label: "MACRO", isActive: vm.settings.macroControlEnabled) {
                        vm.settings.macroControlEnabled.toggle()
                    }
                }
            }
        }
        .padding(.vertical, 18)
        .padding(.horizontal, 16)
        .background(
            RoundedRectangle(cornerRadius: 28, style: .continuous)
                .fill(Color.black.opacity(0.72))
                .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 28, style: .continuous))
        )
    }

    private func controlCircle(icon: String, label: String, isActive: Bool, action: @escaping () -> Void) -> some View {
        Button {
            vm.triggerHaptic(.light)
            action()
        } label: {
            VStack(spacing: 6) {
                Image(systemName: icon)
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundColor(isActive ? .black : .white)
                    .frame(width: 48, height: 48)
                    .background(Circle().fill(isActive ? Color.yellow : Color.white.opacity(0.14)))
                Text(label)
                    .font(.system(size: 10, weight: .bold))
                    .foregroundColor(isActive ? .yellow : .white.opacity(0.85))
            }
        }
    }
}

// MARK: - PhotographicStylesStudioBar (Matches reference 2D dot-grid pad + intensity slider)

struct PhotographicStylesStudioBar: View {
    @ObservedObject var vm: CameraViewModel
    @ObservedObject var settings: CameraSettings

    var body: some View {
        VStack(spacing: 12) {
            // Preset label & swipeable dots
            VStack(spacing: 6) {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 10) {
                        ForEach(PhotographicStylePreset.allCases) { preset in
                            let active = vm.settings.styleConfig.preset == preset
                            Button {
                                vm.triggerHaptic(.selection)
                                vm.settings.styleConfig.selectPreset(preset)
                                vm.syncFilteredPreviewFlag()
                            } label: {
                                Text(preset.rawValue.uppercased())
                                    .font(.system(size: 11, weight: .bold))
                                    .foregroundColor(active ? .yellow : .white.opacity(0.65))
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 5)
                                    .background(Capsule().fill(active ? Color.white.opacity(0.16) : Color.clear))
                            }
                        }
                    }
                    .padding(.horizontal, 16)
                }

                Text("Pipeline Core Image alternatif")
                    .font(.system(size: 9))
                    .foregroundColor(.white.opacity(0.45))
            }

            HStack(spacing: 22) {
                // Close X button
                Button {
                    vm.triggerHaptic(.light)
                    withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) {
                        vm.showStylesStudio = false
                    }
                    vm.syncFilteredPreviewFlag()
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundColor(.white)
                        .frame(width: 44, height: 44)
                        .background(Circle().fill(Color.white.opacity(0.14)))
                }

                // 2D Tone / Color interactive dot-grid control pad
                StyleControlPadView(
                    tone: $settings.styleConfig.tone,
                    color: $settings.styleConfig.color
                ) {
                    vm.syncFilteredPreviewFlag()
                }

                // Reset button
                Button {
                    vm.triggerHaptic(.light)
                    vm.settings.styleConfig.reset()
                    vm.syncFilteredPreviewFlag()
                } label: {
                    Image(systemName: "arrow.counterclockwise")
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundColor(.white)
                        .frame(width: 44, height: 44)
                        .background(Circle().fill(Color.white.opacity(0.14)))
                }
            }

            // Palette / Intensity slider
            HStack(spacing: 10) {
                Text("INTENSITY")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundColor(.white.opacity(0.7))
                Slider(value: $settings.styleConfig.intensity, in: 0...100) { _ in
                    vm.syncFilteredPreviewFlag()
                }
                .tint(.white)
                Text("\(Int(vm.settings.styleConfig.intensity))")
                    .font(.system(size: 11, weight: .bold, design: .monospaced))
                    .foregroundColor(.white)
                    .frame(width: 28)
            }
            .padding(.horizontal, 36)
        }
    }
}

struct StyleControlPadView: View {
    @Binding var tone: Double   // -100...100 (Y axis)
    @Binding var color: Double  // -100...100 (X axis)
    var onChanged: () -> Void

    private let padSize: CGFloat = 112
    private let gridDots = 7

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [
                            Color.purple.opacity(0.28),
                            Color.orange.opacity(0.25),
                            Color.black.opacity(0.6)
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )

            // Dot matrix grid matching reference videos
            VStack(spacing: (padSize - 24) / CGFloat(gridDots - 1)) {
                ForEach(0..<gridDots, id: \.self) { _ in
                    HStack(spacing: (padSize - 24) / CGFloat(gridDots - 1)) {
                        ForEach(0..<gridDots, id: \.self) { _ in
                            Circle()
                                .fill(Color.white.opacity(0.45))
                                .frame(width: 2.5, height: 2.5)
                        }
                    }
                }
            }

            // Draggable puck
            Circle()
                .fill(Color.white)
                .frame(width: 22, height: 22)
                .shadow(color: .black.opacity(0.4), radius: 6)
                .offset(
                    x: CGFloat(color / 100.0) * (padSize / 2 - 14),
                    y: -CGFloat(tone / 100.0) * (padSize / 2 - 14)
                )
        }
        .frame(width: padSize, height: padSize)
        .overlay(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .stroke(Color.white.opacity(0.18), lineWidth: 1)
        )
        .gesture(
            DragGesture(minimumDistance: 0)
                .onChanged { value in
                    let half = padSize / 2 - 14
                    let nx = Double(max(-half, min(half, value.location.x - padSize / 2)) / half)
                    let ny = Double(-max(-half, min(half, value.location.y - padSize / 2)) / half)
                    color = (nx * 100).rounded()
                    tone = (ny * 100).rounded()
                    onChanged()
                }
        )
    }
}

// MARK: - Panorama Overlay

struct PanoramaOverlayView: View {
    let isCapturing: Bool
    let progress: Double
    let preview: UIImage?

    var body: some View {
        VStack {
            Spacer()
            ZStack(alignment: .leading) {
                RoundedRectangle(cornerRadius: 6)
                    .fill(Color.black.opacity(0.55))
                    .frame(height: 64)

                if let preview {
                    Image(uiImage: preview)
                        .resizable()
                        .scaledToFit()
                        .frame(maxWidth: .infinity, maxHeight: 60, alignment: .leading)
                        .clipped()
                }

                Rectangle()
                    .fill(Color.yellow)
                    .frame(height: 1.5)

                if !isCapturing {
                    HStack(spacing: 8) {
                        Image(systemName: "arrow.right")
                            .font(.system(size: 20, weight: .bold))
                            .foregroundColor(.yellow)
                        Text("Geser kamera secara perlahan")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundColor(.white)
                    }
                    .padding(.leading, 16)
                }
            }
            .padding(.horizontal, 18)

            if isCapturing {
                ProgressView(value: progress)
                    .tint(.yellow)
                    .padding(.horizontal, 24)
                    .padding(.top, 6)
            }
            Spacer()
        }
        .allowsHitTesting(false)
    }
}

// MARK: - Permissions View

struct PermissionsView: View {
    let cameraGranted: Bool
    let micGranted: Bool
    let photoGranted: Bool
    var onOpenSettings: () -> Void

    var body: some View {
        VStack(spacing: 18) {
            Image(systemName: "camera.aperture")
                .font(.system(size: 56))
                .foregroundColor(.yellow)

            Text("Izin Akses Diperlukan")
                .font(.title2.bold())
                .foregroundColor(.white)

            Text("Aktifkan izin berikut di Pengaturan iOS agar semua fitur kamera berfungsi penuh:")
                .font(.subheadline)
                .foregroundColor(.white.opacity(0.75))
                .multilineTextAlignment(.center)
                .padding(.horizontal, 32)

            VStack(alignment: .leading, spacing: 10) {
                statusRow(title: "Kamera", granted: cameraGranted)
                statusRow(title: "Mikrofon", granted: micGranted)
                statusRow(title: "Galeri Foto", granted: photoGranted)
            }
            .padding()
            .background(RoundedRectangle(cornerRadius: 16).fill(Color.white.opacity(0.08)))
            .padding(.horizontal, 28)

            Button(action: onOpenSettings) {
                Text("Buka Pengaturan")
                    .font(.headline)
                    .foregroundColor(.black)
                    .padding(.horizontal, 28)
                    .padding(.vertical, 12)
                    .background(Capsule().fill(Color.yellow))
            }
        }
        .padding()
    }

    private func statusRow(title: String, granted: Bool) -> some View {
        HStack {
            Image(systemName: granted ? "checkmark.circle.fill" : "xmark.circle.fill")
                .foregroundColor(granted ? .green : .red)
            Text(title)
                .foregroundColor(.white)
            Spacer()
            Text(granted ? "Diizinkan" : "Ditolak")
                .font(.caption.bold())
                .foregroundColor(granted ? .green : .red)
        }
    }
}

// MARK: - Settings View

struct CameraSettingsView: View {
    @ObservedObject var settings: CameraSettings
    @ObservedObject var vm: CameraViewModel
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                Section("CAMERA") {
                    Toggle("Preserve Settings", isOn: $settings.preserveSettings)
                    Toggle("Grid", isOn: $settings.showGrid)
                    Toggle("Level", isOn: $settings.showLevel)
                    Toggle("Mirror Front Camera", isOn: $settings.mirrorFrontCamera)
                    Toggle("Lens Correction", isOn: $settings.lensCorrection)
                    Toggle("Macro Control", isOn: $settings.macroControlEnabled)
                    Picker("Default Camera Mode", selection: $settings.defaultMode) {
                        ForEach(vm.availableModes) { mode in
                            Text(mode.displayTitle).tag(mode)
                        }
                    }
                }

                Section("PHOTO") {
                    Picker("Photo Format", selection: $settings.photoFormat) {
                        ForEach(PhotoFormatOption.allCases) { fmt in
                            if fmt != .raw || vm.manager.photoManager.isRawSupported {
                                Text(fmt.rawValue).tag(fmt)
                            }
                        }
                    }
                    Picker("Resolution", selection: $settings.photoResolution) {
                        ForEach(PhotoResolutionOption.allCases) { res in
                            Text(res.displayName).tag(res)
                        }
                    }
                    Picker("Live Photo Default", selection: $settings.defaultLivePhoto) {
                        ForEach(LivePhotoMode.allCases) { live in
                            Text(live.label).tag(live)
                        }
                    }
                }

                Section("VIDEO") {
                    Picker("Default Resolution", selection: $settings.defaultVideoResolution) {
                        ForEach(VideoResolutionOption.allCases) { res in
                            Text(res.rawValue).tag(res)
                        }
                    }
                    Picker("Default Frame Rate", selection: $settings.defaultVideoFPS) {
                        let list = vm.supportedVideoCombos[settings.defaultVideoResolution] ?? [.fps24, .fps30, .fps60]
                        ForEach(list) { fps in
                            Text("\(fps.rawValue) fps").tag(fps)
                        }
                    }
                    if vm.supportsHDR {
                        Toggle("HDR Video", isOn: $settings.hdrVideoEnabled)
                    }
                    Toggle("Video Stabilization", isOn: $settings.videoStabilizationEnabled)
                    Toggle("Audio Recording", isOn: $settings.audioRecordingEnabled)
                }

                Section("INTERFACE") {
                    Toggle("Haptic Feedback", isOn: $settings.hapticFeedback)
                    Toggle("Shutter Sound", isOn: $settings.shutterSound)
                    Toggle("Dark Interface", isOn: $settings.darkInterface)
                    Toggle("Show Zoom Labels", isOn: $settings.showZoomLabels)
                    Button("Reset Camera Settings", role: .destructive) {
                        settings.resetAll()
                        vm.syncFilteredPreviewFlag()
                    }
                }
            }
            .navigationTitle("Pengaturan Kamera")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Selesai") { dismiss() }
                        .foregroundColor(.yellow)
                }
            }
        }
        .preferredColorScheme(.dark)
    }
}

// MARK: - In-App Photo Library Gallery

struct PhotoLibraryView: View {
    @ObservedObject var vm: CameraViewModel
    @Environment(\.dismiss) private var dismiss
    @State private var selectedItem: CapturedMediaItem?

    private let grid = [
        GridItem(.flexible(), spacing: 2),
        GridItem(.flexible(), spacing: 2),
        GridItem(.flexible(), spacing: 2)
    ]

    var body: some View {
        NavigationStack {
            ScrollView {
                if vm.galleryItems.isEmpty {
                    VStack(spacing: 12) {
                        Image(systemName: "photo.on.rectangle.angled")
                            .font(.system(size: 46))
                            .foregroundColor(.white.opacity(0.45))
                        Text("Galeri Kosong")
                            .font(.headline)
                            .foregroundColor(.white)
                        Text("Ambil foto atau rekam video untuk melihat hasilnya di sini.")
                            .font(.subheadline)
                            .foregroundColor(.white.opacity(0.65))
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, 32)
                    }
                    .padding(.top, 80)
                } else {
                    LazyVGrid(columns: grid, spacing: 2) {
                        ForEach(vm.galleryItems) { item in
                            GalleryThumbnailCell(item: item)
                                .onTapGesture {
                                    selectedItem = item
                                }
                        }
                    }
                }
            }
            .background(Color.black)
            .navigationTitle("Galeri")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Tutup") { dismiss() }
                        .foregroundColor(.yellow)
                }
            }
            .sheet(item: $selectedItem) { item in
                MediaDetailView(item: item) {
                    vm.deleteAsset(item)
                    selectedItem = nil
                }
            }
        }
        .preferredColorScheme(.dark)
    }
}

struct GalleryThumbnailCell: View {
    let item: CapturedMediaItem
    @State private var image: UIImage?

    var body: some View {
        ZStack(alignment: .bottomTrailing) {
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
                    .frame(height: 124)
                    .clipped()
            } else {
                Rectangle()
                    .fill(Color.white.opacity(0.08))
                    .frame(height: 124)
            }

            if item.mediaType == .video {
                Text(formatDuration(item.duration))
                    .font(.system(size: 10, weight: .bold, design: .monospaced))
                    .foregroundColor(.white)
                    .padding(.horizontal, 5)
                    .padding(.vertical, 2)
                    .background(Capsule().fill(Color.black.opacity(0.65)))
                    .padding(5)
            }
        }
        .onAppear {
            let mgr = PHImageManager.default()
            let opts = PHImageRequestOptions()
            opts.deliveryMode = .opportunistic
            mgr.requestImage(for: item.asset, targetSize: CGSize(width: 240, height: 240), contentMode: .aspectFill, options: opts) { img, _ in
                self.image = img
            }
        }
    }

    private func formatDuration(_ d: TimeInterval) -> String {
        let s = Int(d)
        return String(format: "%d:%02d", s / 60, s % 60)
    }
}

struct MediaDetailView: View {
    let item: CapturedMediaItem
    var onDelete: () -> Void
    @Environment(\.dismiss) private var dismiss

    @State private var fullImage: UIImage?
    @State private var player: AVPlayer?
    @State private var shareURL: URL?
    @State private var showShareSheet = false

    var body: some View {
        NavigationStack {
            ZStack {
                Color.black.ignoresSafeArea()

                if item.mediaType == .video, let player {
                    VideoPlayer(player: player)
                        .ignoresSafeArea(edges: .bottom)
                } else if let fullImage {
                    Image(uiImage: fullImage)
                        .resizable()
                        .scaledToFit()
                } else {
                    ProgressView().tint(.yellow)
                }
            }
            .navigationTitle(item.creationDate.formatted(date: .abbreviated, time: .shortened))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Tutup") { dismiss() }
                }
                ToolbarItemGroup(placement: .bottomBar) {
                    Button {
                        prepareShare()
                    } label: {
                        Image(systemName: "square.and.arrow.up")
                    }

                    Spacer()

                    Text("\(item.pixelWidth) × \(item.pixelHeight)")
                        .font(.caption.monospaced())
                        .foregroundColor(.secondary)

                    Spacer()

                    Button(role: .destructive) {
                        onDelete()
                    } label: {
                        Image(systemName: "trash")
                    }
                }
            }
            .sheet(isPresented: $showShareSheet) {
                if let url = shareURL {
                    ActivityShareSheet(items: [url])
                } else if let img = fullImage {
                    ActivityShareSheet(items: [img])
                }
            }
            .onAppear {
                loadAsset()
            }
            .onDisappear {
                player?.pause()
            }
        }
        .preferredColorScheme(.dark)
    }

    private func loadAsset() {
        if item.mediaType == .video {
            let opts = PHVideoRequestOptions()
            opts.deliveryMode = .highQualityFormat
            opts.isNetworkAccessAllowed = true
            PHImageManager.default().requestAVAsset(forVideo: item.asset, options: opts) { avAsset, _, _ in
                DispatchQueue.main.async {
                    if let avAsset {
                        self.player = AVPlayer(playerItem: AVPlayerItem(asset: avAsset))
                        if let urlAsset = avAsset as? AVURLAsset {
                            self.shareURL = urlAsset.url
                        }
                    }
                }
            }
        } else {
            let opts = PHImageRequestOptions()
            opts.deliveryMode = .highQualityFormat
            opts.isNetworkAccessAllowed = true
            PHImageManager.default().requestImage(
                for: item.asset,
                targetSize: CGSize(width: 2048, height: 2048),
                contentMode: .aspectFit,
                options: opts
            ) { img, _ in
                DispatchQueue.main.async {
                    self.fullImage = img
                }
            }
        }
    }

    private func prepareShare() {
        if shareURL != nil || fullImage != nil {
            showShareSheet = true
        }
    }
}

struct ActivityShareSheet: UIViewControllerRepresentable {
    let items: [Any]
    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }
    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}