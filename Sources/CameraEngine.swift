import Foundation
import AVFoundation
import CoreImage
import CoreMotion
import Photos
import UIKit
import SwiftUI

struct CamConfig {
    var mode: CamMode
    var position: AVCaptureDevice.Position
    var res: VideoRes
    var fps: Int
    var dolby: Bool
    var graded: Bool
    var stabilize: Bool
    var slomoFPS: Int
    var live: Bool
    var night: Bool
}

struct VideoPlan {
    var format: AVCaptureDevice.Format?
    var fps: Int = 30
    var dv: Bool = false
    var note: String? = nil
}

final class PhotoJob: NSObject, AVCapturePhotoCaptureDelegate {
    var photoData: Data?
    var movieURL: URL?
    var failed = false
    var onDone: ((PhotoJob) -> Void)?

    func photoOutput(_ output: AVCapturePhotoOutput, didFinishProcessingPhoto photo: AVCapturePhoto, error: Error?) {
        if error != nil { failed = true; return }
        photoData = photo.fileDataRepresentation()
    }

    func photoOutput(_ output: AVCapturePhotoOutput, didFinishProcessingLivePhotoToMovieFileAt outputFileURL: URL, duration: CMTime, photoDisplayTime: CMTime, resolvedSettings: AVCaptureResolvedPhotoSettings, error: Error?) {
        if error == nil { movieURL = outputFileURL }
    }

    func photoOutput(_ output: AVCapturePhotoOutput, didFinishCaptureFor resolvedSettings: AVCaptureResolvedPhotoSettings, error: Error?) {
        if error != nil { failed = true }
        onDone?(self)
    }
}

final class CameraEngine: NSObject, ObservableObject {
    // MARK: Status UI
    @Published var mode: CamMode = .photo
    @Published var position: AVCaptureDevice.Position = .back
    @Published var lensOptions: [LensOption] = []
    @Published var zoomLabel = "1×"
    @Published var flash: FlashOpt = .off
    @Published var livePhoto = false
    @Published var night = false
    @Published var timer = 0
    @Published var countdown: Int? = nil
    @Published var aspect: AspectOpt = .r43
    @Published var ev: Float = 0
    @Published var isRecording = false
    @Published var recordSeconds: Double = 0
    @Published var toast: String? = nil
    @Published var thumbnail: UIImage? = nil
    @Published var focusPoint: CGPoint? = nil
    @Published var focusLocked = false
    @Published var histogram: [Float] = []
    @Published var rollDeg: Double = 0
    @Published var useGradedPreview = true

    @Published var videoRes: VideoRes = .uhd
    @Published var fps: Int = 30
    @Published var dolby = true
    @Published var dolbySupported = true
    @Published var dolbyActive = false
    @Published var stabilize = true
    @Published var torch = false
    @Published var slomoFPS = 240
    @Published var tlInterval: Double = 1.0
    @Published var formatInfo = ""

    @Published var aperture: Float = 4.5
    @Published var lighting: LightingFX = .natural

    @Published var panoRight = true
    @Published var panoActive = false
    @Published var panoProgress: Double = 0
    @Published var panoPreview: UIImage? = nil

    @Published var manualExposure = false
    @Published var isoValue: Float = 100
    @Published var shutterT: Double = 0.5
    @Published var isoMin: Float = 25
    @Published var isoMax: Float = 1600
    @Published var manualFocus = false
    @Published var lensPos: Float = 0.5
    @Published var manualWB = false
    @Published var wbKelvin: Float = 5500

    let look: LookState
    let prefs: Prefs

    // MARK: Sesi
    let session = AVCaptureSession()
    private let sessionQueue = DispatchQueue(label: "kp.session")
    private let videoQueue = DispatchQueue(label: "kp.video", qos: .userInitiated)
    private let audioQueue = DispatchQueue(label: "kp.audio")
    private let photoOutput = AVCapturePhotoOutput()
    private let videoData = AVCaptureVideoDataOutput()
    private let audioData = AVCaptureAudioDataOutput()
    private let movieOutput = AVCaptureMovieFileOutput()
    private var device: AVCaptureDevice?
    private var zoomBase: CGFloat = 1
    private var zoomAtGesture: CGFloat = 1
    private var jobs: [Int64: PhotoJob] = [:]
    private var slomoPending = false

    weak var previewLayer: AVCaptureVideoPreviewLayer?
    weak var displayLayer: AVSampleBufferDisplayLayer?

    let ciContext = CIContext(options: nil)
    private let srgb = CGColorSpace(name: CGColorSpace.sRGB)!
    private let p3 = CGColorSpace(name: CGColorSpace.displayP3)!
    private let previewPool = BufferPool()
    private let overlayPool = BufferPool()
    private let recordPool = BufferPool()

    private let motion = CMMotionManager()
    private lazy var pano = PanoStitcher(context: ciContext, motion: motion)
    private var panoRunning = false
    private var lastFramePB: CVPixelBuffer?

    // Dipakai di videoQueue
    private var recorder: MovieRecorder?
    private var recordRequest: (audio: Bool, timelapse: Bool)?
    private var tlLastPTS: CMTime = .invalid
    private var tlFrame: Int64 = 0
    private var tlIntervalSnap: Double = 1
    private var frameCount = 0
    private var frontNoMirrorSnap = false
    private var overlaySnap = (zebra: false, peaking: false, hist: false)

    private var recTimer: Timer?
    private var recStart = Date()
    private var toastToken = 0

    init(look: LookState, prefs: Prefs) {
        self.look = look
        self.prefs = prefs
        super.init()
        videoData.alwaysDiscardsLateVideoFrames = true
        videoData.videoSettings = [kCVPixelBufferPixelFormatTypeKey as String: Int(kCVPixelFormatType_32BGRA)]
        videoData.setSampleBufferDelegate(self, queue: videoQueue)
        audioData.setSampleBufferDelegate(self, queue: audioQueue)
        NotificationCenter.default.addObserver(self, selector: #selector(runtimeError(_:)), name: .AVCaptureSessionRuntimeError, object: session)
        if prefs.preserve { restoreSaved() }
    }

    // MARK: Siklus hidup
    func start() {
        AVCaptureDevice.requestAccess(for: .video) { [weak self] ok in
            guard let self = self else { return }
            guard ok else { self.say("Izin kamera ditolak. Aktifkan di Pengaturan iPhone."); return }
            AVCaptureDevice.requestAccess(for: .audio) { _ in
                PhotoSaver.requestAccess { _ in self.refreshThumbnail() }
                DispatchQueue.main.async {
                    self.reconfigure()
                    self.startLevel()
                }
            }
        }
    }

    func stop() {
        if isRecording { stopRecording() }
        if panoActive { stopPano(save: false) }
        stopLevel()
        sessionQueue.async { [weak self] in
            if self?.session.isRunning == true { self?.session.stopRunning() }
        }
    }

    @objc private func runtimeError(_ n: Notification) {
        sessionQueue.async { [weak self] in
            guard let self = self else { return }
            if !self.session.isRunning { self.session.startRunning() }
        }
    }

    // MARK: Konfigurasi
    private func currentConfig() -> CamConfig {
        let wantsGraded = (mode == .video) && look.isActive && !(dolby && dolbySupported)
        return CamConfig(mode: mode, position: position, res: videoRes, fps: fps, dolby: dolby,
                         graded: wantsGraded, stabilize: stabilize, slomoFPS: slomoFPS,
                         live: livePhoto && mode.isStill, night: night)
    }

    func reconfigure() {
        let c = currentConfig()
        frontNoMirrorSnap = (c.position == .front && !prefs.mirrorFront)
        sessionQueue.async { [weak self] in self?.configure(c) }
    }

    private func pickDevice(position: AVCaptureDevice.Position, physical: Bool) -> AVCaptureDevice? {
        if position == .front {
            return AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .front)
        }
        if !physical {
            if let d = AVCaptureDevice.default(.builtInTripleCamera, for: .video, position: .back) { return d }
            if let d = AVCaptureDevice.default(.builtInDualWideCamera, for: .video, position: .back) { return d }
        }
        return AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back)
    }

    private func selectFormat(_ d: AVCaptureDevice, width: Int32, height: Int32, fps: Int, hdr: Bool) -> AVCaptureDevice.Format? {
        var best: AVCaptureDevice.Format?
        for f in d.formats {
            let dim = CMVideoFormatDescriptionGetDimensions(f.formatDescription)
            guard dim.width == width, dim.height == height else { continue }
            let ok = f.videoSupportedFrameRateRanges.contains { $0.minFrameRate <= Double(fps) && Double(fps) <= $0.maxFrameRate }
            guard ok else { continue }
            let sub = CMFormatDescriptionGetMediaSubType(f.formatDescription)
            let is10 = (sub == kCVPixelFormatType_420YpCbCr10BiPlanarVideoRange)
            if hdr {
                guard is10, f.supportedColorSpaces.contains(.HLG_BT2020) else { continue }
            } else {
                guard !is10 else { continue }
            }
            if best == nil || f.videoFieldOfView > best!.videoFieldOfView { best = f }
        }
        return best
    }

    private func plan(_ c: CamConfig, _ d: AVCaptureDevice) -> VideoPlan {
        var p = VideoPlan(format: nil)
        switch c.mode {
        case .photo, .portrait:
            return p
        case .pano:
            p.format = selectFormat(d, width: 1280, height: 720, fps: 30, hdr: false) ?? selectFormat(d, width: 1920, height: 1080, fps: 30, hdr: false)
            p.fps = 30
        case .timelapse:
            p.format = selectFormat(d, width: 1920, height: 1080, fps: 30, hdr: false)
            p.fps = 30
        case .slomo:
            let tries: [(Int32, Int32, Int)] = [(1920, 1080, c.slomoFPS), (1920, 1080, 120), (1280, 720, 240), (1280, 720, 120)]
            for t in tries {
                if let f = selectFormat(d, width: t.0, height: t.1, fps: t.2, hdr: false) {
                    p.format = f
                    p.fps = t.2
                    if t.2 != c.slomoFPS { p.note = "Slo-mo \(c.slomoFPS) fps tidak tersedia, dipakai \(t.2) fps" }
                    break
                }
            }
        case .video:
            var ladder: [(VideoRes, Int)] = [(c.res, c.fps), (c.res, 30), (.hd, c.fps), (.hd, 30)]
            if c.graded { ladder = ladder.map { ($0.0 == .uhd && $0.1 > 30) ? ($0.0, 30) : $0 } }
            for (res, f) in ladder {
                if let fmt = selectFormat(d, width: res.width, height: res.height, fps: f, hdr: c.dolby) {
                    p.format = fmt
                    p.fps = f
                    p.dv = c.dolby
                    if res != c.res || f != c.fps {
                        p.note = "\(c.res.rawValue) \(c.fps) fps tidak tersedia di mode ini, dipakai \(res.rawValue) \(f) fps"
                    }
                    break
                }
            }
            if p.format == nil && c.dolby {
                p.note = "Dolby Vision tidak tersedia di kamera ini, dipakai video biasa"
                if let fmt = selectFormat(d, width: c.res.width, height: c.res.height, fps: 30, hdr: false) {
                    p.format = fmt
                    p.fps = 30
                }
            }
        }
        return p
    }

    private func configure(_ c: CamConfig) {
        session.beginConfiguration()
        for i in session.inputs { session.removeInput(i) }
        for o in session.outputs { session.removeOutput(o) }

        session.automaticallyConfiguresCaptureDeviceForWideColor = c.mode.isStill
        if c.mode.isStill {
            if session.canSetSessionPreset(.photo) { session.sessionPreset = .photo }
        } else {
            if session.canSetSessionPreset(.inputPriority) { session.sessionPreset = .inputPriority }
        }

        let physical = (c.mode == .slomo || c.mode == .pano)
        guard var dev = pickDevice(position: c.position, physical: physical) else {
            session.commitConfiguration()
            say("Kamera tidak tersedia")
            return
        }
        var vp = plan(c, dev)
        if c.mode == .video && c.dolby && vp.dv == false && c.position == .back,
           let w = pickDevice(position: .back, physical: true), w.uniqueID != dev.uniqueID {
            let p2 = plan(c, w)
            if p2.dv { dev = w; vp = p2 }
        }
        let dvPossible = dev.formats.contains { $0.supportedColorSpaces.contains(.HLG_BT2020) }

        guard let input = try? AVCaptureDeviceInput(device: dev), session.canAddInput(input) else {
            session.commitConfiguration()
            say("Tidak bisa membuka kamera")
            return
        }
        session.addInput(input)
        device = dev

        let needMic = (c.mode == .video) || (c.mode.isStill && c.live)
        if needMic, AVCaptureDevice.authorizationStatus(for: .audio) == .authorized,
           let mic = AVCaptureDevice.default(for: .audio),
           let ai = try? AVCaptureDeviceInput(device: mic), session.canAddInput(ai) {
            session.addInput(ai)
        }

        var usesData = false
        switch c.mode {
        case .photo, .portrait:
            if session.canAddOutput(photoOutput) { session.addOutput(photoOutput) }
            if session.canAddOutput(videoData) { session.addOutput(videoData); usesData = true }
        case .pano, .timelapse:
            if session.canAddOutput(videoData) { session.addOutput(videoData); usesData = true }
        case .slomo:
            if session.canAddOutput(movieOutput) { session.addOutput(movieOutput) }
        case .video:
            if c.graded {
                if session.canAddOutput(videoData) { session.addOutput(videoData); usesData = true }
                if session.canAddOutput(audioData) { session.addOutput(audioData) }
            } else {
                if session.canAddOutput(movieOutput) { session.addOutput(movieOutput) }
            }
        }

        do {
            try dev.lockForConfiguration()
            if let f = vp.format {
                dev.activeFormat = f
                let dur = CMTime(value: 1, timescale: CMTimeScale(vp.fps))
                dev.activeVideoMinFrameDuration = dur
                dev.activeVideoMaxFrameDuration = dur
                if vp.dv {
                    dev.activeColorSpace = .HLG_BT2020
                } else if f.supportedColorSpaces.contains(.sRGB) {
                    dev.activeColorSpace = .sRGB
                }
            }
            if dev.isFocusModeSupported(.continuousAutoFocus) { dev.focusMode = .continuousAutoFocus }
            if dev.isExposureModeSupported(.continuousAutoExposure) { dev.exposureMode = .continuousAutoExposure }
            if dev.isWhiteBalanceModeSupported(.continuousAutoWhiteBalance) { dev.whiteBalanceMode = .continuousAutoWhiteBalance }
            if dev.isLowLightBoostSupported { dev.automaticallyEnablesLowLightBoostWhenAvailable = c.night }
            let bias = max(dev.minExposureTargetBias, min(dev.maxExposureTargetBias, ev))
            dev.setExposureTargetBias(bias, completionHandler: nil)
            if c.mode.isStill && c.night {
                dev.activeMaxExposureDuration = CMTime(value: 1, timescale: 4)
            }
            let base = baseZoom(dev)
            zoomBase = base
            dev.videoZoomFactor = max(dev.minAvailableVideoZoomFactor, min(base, dev.maxAvailableVideoZoomFactor))
            dev.unlockForConfiguration()
        } catch {
            say("Gagal mengatur kamera")
        }

        // Koneksi
        if let conn = videoData.connection(with: .video) {
            if conn.isVideoOrientationSupported { conn.videoOrientation = .portrait }
            if conn.isVideoMirroringSupported {
                conn.automaticallyAdjustsVideoMirroring = false
                conn.isVideoMirrored = (c.position == .front)
            }
            if conn.isVideoStabilizationSupported { conn.preferredVideoStabilizationMode = c.stabilize ? .auto : .off }
        }
        if let conn = photoOutput.connection(with: .video) {
            if conn.isVideoOrientationSupported { conn.videoOrientation = .portrait }
            if conn.isVideoMirroringSupported {
                conn.automaticallyAdjustsVideoMirroring = false
                conn.isVideoMirrored = (c.position == .front && prefs.mirrorFront)
            }
        }
        if session.outputs.contains(photoOutput) {
            photoOutput.maxPhotoQualityPrioritization = .quality
            if photoOutput.isLivePhotoCaptureSupported { photoOutput.isLivePhotoCaptureEnabled = c.live }
        }
        if let conn = movieOutput.connection(with: .video) {
            if conn.isVideoOrientationSupported { conn.videoOrientation = .portrait }
            if conn.isVideoMirroringSupported {
                conn.automaticallyAdjustsVideoMirroring = false
                conn.isVideoMirrored = (c.position == .front && prefs.mirrorFront)
            }
            if conn.isVideoStabilizationSupported { conn.preferredVideoStabilizationMode = c.stabilize ? .auto : .off }
            if movieOutput.availableVideoCodecTypes.contains(.hevc) {
                movieOutput.setOutputSettings([AVVideoCodecKey: AVVideoCodecType.hevc], for: conn)
            }
        }
        movieOutput.movieFragmentInterval = CMTime.invalid

        session.commitConfiguration()
        if !session.isRunning { session.startRunning() }

        let lenses = buildLensOptions(dev)
        let info = formatSummary(c, vp)
        let isoLo = dev.activeFormat.minISO
        let isoHi = dev.activeFormat.maxISO
        let label = zoomLabelFor(dev.videoZoomFactor)
        DispatchQueue.main.async {
            self.useGradedPreview = usesData
            self.lensOptions = lenses
            self.zoomLabel = label
            self.dolbySupported = dvPossible
            self.dolbyActive = vp.dv
            self.formatInfo = info
            self.isoMin = isoLo
            self.isoMax = isoHi
            self.manualExposure = false
            self.manualFocus = false
            self.manualWB = false
            if let n = vp.note { self.say(n) }
        }
    }

    private func formatSummary(_ c: CamConfig, _ vp: VideoPlan) -> String {
        guard let f = vp.format else { return "" }
        let d = CMVideoFormatDescriptionGetDimensions(f.formatDescription)
        let res = d.width >= 3000 ? "4K" : (d.width >= 1900 ? "HD" : "720p")
        return "\(res) \(vp.fps)" + (vp.dv ? " DV" : "")
    }

    // MARK: Lensa dan zoom
    private func baseZoom(_ d: AVCaptureDevice) -> CGFloat {
        if d.isVirtualDevice, d.constituentDevices.first?.deviceType == .builtInUltraWideCamera,
           let first = d.virtualDeviceSwitchOverVideoZoomFactors.first {
            return CGFloat(truncating: first)
        }
        return 1
    }

    private func buildLensOptions(_ d: AVCaptureDevice) -> [LensOption] {
        if d.position == .front { return [] }
        var opts: [LensOption] = []
        let base = baseZoom(d)
        let sw = d.virtualDeviceSwitchOverVideoZoomFactors.map { CGFloat(truncating: $0) }
        if d.isVirtualDevice, base > 1 {
            opts.append(LensOption(label: "0.5", zoomFactor: 1))
            opts.append(LensOption(label: "1×", zoomFactor: base))
            if sw.count >= 2 {
                let r = sw[1] / base
                opts.append(LensOption(label: String(format: "%g", Double(r)), zoomFactor: sw[1]))
            } else {
                opts.append(LensOption(label: "2", zoomFactor: base * 2))
            }
        } else {
            opts.append(LensOption(label: "1×", zoomFactor: 1))
            if d.maxAvailableVideoZoomFactor >= 2 { opts.append(LensOption(label: "2", zoomFactor: 2)) }
        }
        return opts
    }

    private func zoomLabelFor(_ factor: CGFloat) -> String {
        let shown = factor / max(zoomBase, 0.01)
        if abs(shown - 1) < 0.02 { return "1×" }
        return String(format: "%.1f×", Double(shown))
    }

    func selectLens(_ l: LensOption) { setZoom(factor: l.zoomFactor, ramp: true) }

    func pinchBegan() {
        sessionQueue.async { [weak self] in self?.zoomAtGesture = self?.device?.videoZoomFactor ?? 1 }
    }

    func pinchChanged(scale: CGFloat) {
        sessionQueue.async { [weak self] in
            guard let self = self else { return }
            self.applyZoom(self.zoomAtGesture * scale, ramp: false)
        }
    }

    func setZoom(factor: CGFloat, ramp: Bool) {
        sessionQueue.async { [weak self] in self?.applyZoom(factor, ramp: ramp) }
    }

    private func applyZoom(_ factor: CGFloat, ramp: Bool) {
        guard let d = device else { return }
        let hi = min(d.maxAvailableVideoZoomFactor, 15 * max(zoomBase, 1))
        let f = max(d.minAvailableVideoZoomFactor, min(factor, hi))
        do {
            try d.lockForConfiguration()
            if ramp { d.ramp(toVideoZoomFactor: f, withRate: 8) } else { d.videoZoomFactor = f }
            d.unlockForConfiguration()
        } catch { return }
        let label = zoomLabelFor(f)
        DispatchQueue.main.async { self.zoomLabel = label }
    }

    // MARK: Fokus, eksposur, kontrol manual
    func focus(atLayerPoint p: CGPoint, lock: Bool) {
        guard let pl = previewLayer else { return }
        let dp = pl.captureDevicePointConverted(fromLayerPoint: p)
        focusPoint = p
        focusLocked = lock
        let token = toastToken + 1
        toastToken = token
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.8) { [weak self] in
            if self?.toastToken == token || !lock { self?.focusPoint = nil }
        }
        sessionQueue.async { [weak self] in
            guard let self = self, let d = self.device else { return }
            do {
                try d.lockForConfiguration()
                if d.isFocusPointOfInterestSupported {
                    d.focusPointOfInterest = dp
                    let m: AVCaptureDevice.FocusMode = lock ? .autoFocus : .continuousAutoFocus
                    if d.isFocusModeSupported(m) { d.focusMode = m }
                }
                if d.isExposurePointOfInterestSupported {
                    d.exposurePointOfInterest = dp
                    let m: AVCaptureDevice.ExposureMode = lock ? .autoExpose : .continuousAutoExposure
                    if d.isExposureModeSupported(m) { d.exposureMode = m }
                }
                d.unlockForConfiguration()
            } catch {}
        }
    }

    func setEV(_ v: Float) {
        ev = v
        sessionQueue.async { [weak self] in
            guard let d = self?.device else { return }
            do {
                try d.lockForConfiguration()
                d.setExposureTargetBias(max(d.minExposureTargetBias, min(d.maxExposureTargetBias, v)), completionHandler: nil)
                d.unlockForConfiguration()
            } catch {}
        }
    }

    func shutterDuration() -> Double {
        guard let d = device else { return 1.0 / 60 }
        let lo = max(CMTimeGetSeconds(d.activeFormat.minExposureDuration), 1.0 / 8000)
        let hi = min(CMTimeGetSeconds(d.activeFormat.maxExposureDuration), 1.0 / 3)
        let t = shutterT
        return exp(log(lo) + (log(hi) - log(lo)) * t)
    }

    func shutterLabel() -> String {
        let s = shutterDuration()
        if s >= 0.5 { return String(format: "%.1fs", s) }
        return "1/\(max(1, Int((1 / s).rounded())))"
    }

    func applyManualExposure() {
        let manual = manualExposure
        let isoV = isoValue
        let dur = shutterDuration()
        sessionQueue.async { [weak self] in
            guard let d = self?.device else { return }
            do {
                try d.lockForConfiguration()
                if manual {
                    let iso = max(d.activeFormat.minISO, min(d.activeFormat.maxISO, isoV))
                    let t = CMTimeMakeWithSeconds(dur, preferredTimescale: 1_000_000_000)
                    d.setExposureModeCustom(duration: t, iso: iso, completionHandler: nil)
                } else if d.isExposureModeSupported(.continuousAutoExposure) {
                    d.exposureMode = .continuousAutoExposure
                }
                d.unlockForConfiguration()
            } catch {}
        }
    }

    func applyManualFocus() {
        let manual = manualFocus
        let pos = lensPos
        sessionQueue.async { [weak self] in
            guard let d = self?.device else { return }
            do {
                try d.lockForConfiguration()
                if manual, d.isLockingFocusWithCustomLensPositionSupported {
                    d.setFocusModeLocked(lensPosition: pos, completionHandler: nil)
                } else if d.isFocusModeSupported(.continuousAutoFocus) {
                    d.focusMode = .continuousAutoFocus
                }
                d.unlockForConfiguration()
            } catch {}
        }
    }

    func applyManualWB() {
        let manual = manualWB
        let k = wbKelvin
        sessionQueue.async { [weak self] in
            guard let d = self?.device else { return }
            do {
                try d.lockForConfiguration()
                if manual, d.isLockingWhiteBalanceWithCustomDeviceGainsSupported {
                    let tt = AVCaptureDevice.WhiteBalanceTemperatureAndTintValues(temperature: k, tint: 0)
                    var g = d.deviceWhiteBalanceGains(for: tt)
                    let mx = d.maxWhiteBalanceGain
                    g.redGain = max(1, min(mx, g.redGain))
                    g.greenGain = max(1, min(mx, g.greenGain))
                    g.blueGain = max(1, min(mx, g.blueGain))
                    d.setWhiteBalanceModeLocked(with: g, completionHandler: nil)
                } else if d.isWhiteBalanceModeSupported(.continuousAutoWhiteBalance) {
                    d.whiteBalanceMode = .continuousAutoWhiteBalance
                }
                d.unlockForConfiguration()
            } catch {}
        }
    }

    func applyNight() {
        reconfigure()
    }

    func applyTorch() {
        let on = torch
        sessionQueue.async { [weak self] in
            guard let d = self?.device, d.hasTorch else { return }
            do {
                try d.lockForConfiguration()
                d.torchMode = on ? .on : .off
                d.unlockForConfiguration()
            } catch {}
        }
    }

    // MARK: Perubahan mode
    func setMode(_ m: CamMode) {
        guard m != mode, !isRecording, !panoActive else { return }
        mode = m
        saveState()
        reconfigure()
    }

    func flipCamera() {
        guard !isRecording, !panoActive else { return }
        position = (position == .back) ? .front : .back
        reconfigure()
    }

    func lookChanged() {
        // Di mode video, LUT/Log memakai jalur sendiri dan tidak bisa bersama Dolby Vision
        guard mode == .video, !isRecording else { return }
        if look.isActive && dolby && dolbySupported {
            dolby = false
            say("Dolby Vision dimatikan karena LUT/Gaya aktif")
        }
        reconfigure()
    }

    func setDolby(_ on: Bool) {
        guard !isRecording else { return }
        dolby = on
        if on && look.isActive {
            look.presetIndex = -1
            look.logOn = false
            look.styleIndex = 0
            look.resetAdjust()
            look.clearImported()
            say("LUT/Gaya dimatikan karena Dolby Vision aktif")
        }
        reconfigure()
    }

    // MARK: Jepret
    func shutterPressed() {
        switch mode {
        case .photo, .portrait:
            if timer > 0 { startCountdown(timer) } else { capturePhoto() }
        case .video, .slomo, .timelapse:
            if isRecording { stopRecording() } else { startRecording() }
        case .pano:
            if panoActive { stopPano(save: true) } else { startPano() }
        }
    }

    private func startCountdown(_ n: Int) {
        countdown = n
        func tick(_ left: Int) {
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak self] in
                guard let self = self, self.countdown != nil else { return }
                if left <= 1 {
                    self.countdown = nil
                    self.capturePhoto()
                } else {
                    self.countdown = left - 1
                    tick(left - 1)
                }
            }
        }
        tick(n)
    }

    func cancelCountdown() { countdown = nil }

    private func capturePhoto() {
        let willProcess = look.isActive || mode == .portrait || aspect != .r43
        let wantLive = livePhoto && !willProcess
        if livePhoto && willProcess {
            say("Live Photo tidak ikut tersimpan saat Gaya, Potret, atau rasio non-4:3 aktif")
        }
        let snapFlash = flash
        let snapNight = night
        let snapAspect = aspect
        let snapMode = mode
        let snapLighting = lighting
        let snapAperture = aperture
        let snapHEIF = prefs.useHEIF
        let snapFast = prefs.fastShooting
        sessionQueue.async { [weak self] in
            guard let self = self else { return }
            guard self.session.outputs.contains(self.photoOutput) else { return }
            let useHEVC = snapHEIF && self.photoOutput.availablePhotoCodecTypes.contains(.hevc)
            let codec: AVVideoCodecType = useHEVC ? .hevc : .jpeg
            let settings = AVCapturePhotoSettings(format: [AVVideoCodecKey: codec])
            if self.photoOutput.supportedFlashModes.contains(snapFlash.av) { settings.flashMode = snapFlash.av }
            var liveURL: URL?
            if wantLive && self.photoOutput.isLivePhotoCaptureEnabled {
                let u = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".mov")
                settings.livePhotoMovieFileURL = u
                liveURL = u
            }
            if liveURL != nil {
                settings.photoQualityPrioritization = .balanced
            } else if snapNight {
                settings.photoQualityPrioritization = .quality
            } else {
                settings.photoQualityPrioritization = snapFast ? .speed : .balanced
            }
            let job = PhotoJob()
            let id = settings.uniqueID
            job.onDone = { [weak self] j in
                guard let self = self else { return }
                self.jobs.removeValue(forKey: id)
                self.finishPhoto(j, willProcess: willProcess, mode: snapMode, aspect: snapAspect,
                                 lighting: snapLighting, aperture: snapAperture, heif: useHEVC)
            }
            self.jobs[id] = job
            self.photoOutput.capturePhoto(with: settings, delegate: job)
        }
    }

    private func finishPhoto(_ job: PhotoJob, willProcess: Bool, mode: CamMode, aspect: AspectOpt,
                             lighting: LightingFX, aperture: Float, heif: Bool) {
        guard let data = job.photoData, !job.failed else {
            say("Gagal mengambil foto")
            return
        }
        var out = data
        var liveMovie = job.movieURL
        if willProcess {
            if let src = CIImage(data: data, options: [.applyOrientationProperty: true]) {
                var ci = src
                if mode == .portrait {
                    if let p = PortraitProcessor.process(ci, aperture: aperture, lighting: lighting, context: ciContext) {
                        ci = p
                    } else {
                        say("Tidak ada orang terdeteksi, foto disimpan tanpa efek Potret")
                    }
                }
                ci = look.engine.apply(ci, space: p3)
                if aspect != .r43 { ci = cropAspect(ci, ratio: aspect.ratio) }
                if let enc = encodeStill(ci, original: data, heif: heif, space: p3, context: ciContext) { out = enc }
            }
            if let m = liveMovie { try? FileManager.default.removeItem(at: m) }
            liveMovie = nil
        }
        if let m = liveMovie {
            PhotoSaver.saveLive(photoData: out, movieURL: m) { [weak self] ok in
                if !ok { self?.say("Gagal menyimpan Live Photo") }
                self?.refreshThumbnail()
            }
        } else {
            PhotoSaver.savePhoto(data: out) { [weak self] ok in
                if !ok { self?.say("Gagal menyimpan foto. Cek izin Foto.") }
                self?.refreshThumbnail()
            }
        }
    }

    private func cropAspect(_ ci: CIImage, ratio: CGFloat) -> CIImage {
        let e = ci.extent
        let cur = e.width / e.height
        var r = e
        if cur > ratio {
            let nw = (e.height * ratio).rounded()
            r = CGRect(x: (e.midX - nw / 2).rounded(), y: e.minY, width: nw, height: e.height)
        } else {
            let nh = (e.width / ratio).rounded()
            r = CGRect(x: e.minX, y: (e.midY - nh / 2).rounded(), width: e.width, height: nh)
        }
        return ci.cropped(to: r).transformed(by: CGAffineTransform(translationX: -r.minX, y: -r.minY))
    }

    // MARK: Rekam video
    private func startRecording() {
        isRecording = true
        recordSeconds = 0
        recStart = Date()
        recTimer?.invalidate()
        recTimer = Timer.scheduledTimer(withTimeInterval: 0.25, repeats: true) { [weak self] _ in
            guard let self = self else { return }
            self.recordSeconds = Date().timeIntervalSince(self.recStart)
        }
        let m = mode
        let graded = (m == .video) && useGradedPreview
        if m == .timelapse || graded {
            let tl = (m == .timelapse)
            let interval = tlInterval
            videoQueue.async { [weak self] in
                guard let self = self else { return }
                self.tlLastPTS = .invalid
                self.tlFrame = 0
                self.tlIntervalSnap = interval
                self.recordRequest = (audio: !tl, timelapse: tl)
            }
        } else {
            let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".mov")
            let slomo = (m == .slomo)
            slomoPending = slomo
            sessionQueue.async { [weak self] in
                guard let self = self else { return }
                guard !self.movieOutput.isRecording else { return }
                self.movieOutput.startRecording(to: url, recordingDelegate: self)
            }
        }
    }

    private func stopRecording() {
        recTimer?.invalidate()
        recTimer = nil
        isRecording = false
        if movieOutput.isRecording || slomoPending || (mode == .video && !useGradedPreview) {
            sessionQueue.async { [weak self] in
                guard let self = self else { return }
                if self.movieOutput.isRecording { self.movieOutput.stopRecording() }
            }
        }
        videoQueue.async { [weak self] in
            guard let self = self else { return }
            let r = self.recorder
            self.recorder = nil
            self.recordRequest = nil
            r?.finish { url in
                guard let url = url else { self.say("Rekaman gagal disimpan"); return }
                PhotoSaver.saveVideo(url: url) { [weak self] ok in
                    if !ok { self?.say("Gagal menyimpan video. Cek izin Foto.") }
                    self?.refreshThumbnail()
                }
            }
        }
    }

    // MARK: Panorama
    private func startPano() {
        guard let d = device else { return }
        let dim = CMVideoFormatDescriptionGetDimensions(d.activeFormat.formatDescription)
        let fw = Int(min(dim.width, dim.height))
        let fh = Int(max(dim.width, dim.height))
        let fov = d.activeFormat.videoFieldOfView
        let right = panoRight
        stopLevel()
        pano.onUpdate = { [weak self] prog, img in
            self?.panoProgress = prog
            if let img = img { self?.panoPreview = img }
        }
        pano.onAutoStop = { [weak self] in
            guard let self = self, self.panoActive else { return }
            self.stopPano(save: true)
        }
        guard pano.start(frameWidth: fw, frameHeight: fh, fovDegrees: fov, rightward: right) else {
            say("Sensor gerak tidak tersedia")
            startLevel()
            return
        }
        panoProgress = 0
        panoPreview = nil
        panoActive = true
        videoQueue.async { [weak self] in self?.panoRunning = true }
    }

    func stopPano(save: Bool) {
        panoActive = false
        videoQueue.async { [weak self] in
            guard let self = self else { return }
            self.panoRunning = false
            let last = self.lastFramePB
            var img: UIImage? = nil
            if save {
                img = self.pano.finish(lastFrame: last)
            } else {
                self.pano.cancel()
            }
            DispatchQueue.main.async {
                self.startLevel()
                self.panoPreview = nil
                self.panoProgress = 0
                guard save else { return }
                guard let img = img, let data = img.jpegData(compressionQuality: 0.93) else {
                    self.say("Geser lebih jauh (minimal sekitar 10°) dan stabil")
                    return
                }
                PhotoSaver.savePhoto(data: data) { [weak self] ok in
                    self?.say(ok ? "Panorama tersimpan" : "Gagal menyimpan panorama")
                    self?.refreshThumbnail()
                }
            }
        }
    }

    // MARK: Level (garis horizon)
    func startLevel() {
        guard motion.isDeviceMotionAvailable else { return }
        motion.deviceMotionUpdateInterval = 1.0 / 20.0
        motion.startDeviceMotionUpdates(to: .main) { [weak self] dm, _ in
            guard let dm = dm else { return }
            let g = dm.gravity
            let deg = atan2(g.x, -g.y) * 180 / Double.pi
            self?.rollDeg = abs(g.y) > 0.5 ? deg : 0
        }
    }

    func stopLevel() { motion.stopDeviceMotionUpdates() }

    // MARK: Lain-lain
    func say(_ text: String) {
        DispatchQueue.main.async {
            self.toast = text
            let token = self.toastToken + 1
            self.toastToken = token
            DispatchQueue.main.asyncAfter(deadline: .now() + 3) { [weak self] in
                if self?.toastToken == token { self?.toast = nil }
            }
        }
    }

    func refreshThumbnail() {
        PhotoSaver.latestThumbnail { [weak self] img in self?.thumbnail = img }
    }

    func openPhotos() {
        if let u = URL(string: "photos-redirect://") { UIApplication.shared.open(u) }
    }

    func updateOverlaySnapshot() {
        let s = (zebra: prefs.showZebra, peaking: prefs.showPeaking, hist: prefs.showHistogram)
        videoQueue.async { [weak self] in self?.overlaySnap = s }
    }

    func saveState() {
        guard prefs.preserve else { return }
        let u = UserDefaults.standard
        u.set(mode.rawValue, forKey: "s.mode")
        u.set(look.styleIndex, forKey: "s.style")
        u.set(look.tone, forKey: "s.tone")
        u.set(look.color, forKey: "s.color")
        u.set(look.palette, forKey: "s.palette")
        u.set(livePhoto, forKey: "s.live")
        u.set(night, forKey: "s.night")
        u.set(aspect.rawValue, forKey: "s.aspect")
    }

    private func restoreSaved() {
        let u = UserDefaults.standard
        if let m = u.string(forKey: "s.mode"), let mm = CamMode(rawValue: m) { mode = mm }
        if u.object(forKey: "s.style") != nil {
            look.styleIndex = u.integer(forKey: "s.style")
            look.tone = u.double(forKey: "s.tone")
            look.color = u.double(forKey: "s.color")
            look.palette = u.object(forKey: "s.palette") as? Double ?? 100
        }
        livePhoto = u.bool(forKey: "s.live")
        night = u.bool(forKey: "s.night")
        if let a = u.string(forKey: "s.aspect"), let aa = AspectOpt(rawValue: a) { aspect = aa }
    }
}

// MARK: - Delegasi rekaman film
extension CameraEngine: AVCaptureFileOutputRecordingDelegate {
    func fileOutput(_ output: AVCaptureFileOutput, didFinishRecordingTo outputFileURL: URL, from connections: [AVCaptureConnection], error: Error?) {
        var okFile = (error == nil)
        if let e = error as NSError?, let flag = e.userInfo[AVErrorRecordingSuccessfullyFinishedKey] as? Bool, flag { okFile = true }
        guard okFile else { say("Rekaman gagal"); return }
        let wasSlomo = slomoPending
        slomoPending = false
        if wasSlomo {
            exportSlowMotion(outputFileURL, fps: slomoFPS)
        } else {
            PhotoSaver.saveVideo(url: outputFileURL) { [weak self] ok in
                if !ok { self?.say("Gagal menyimpan video. Cek izin Foto.") }
                self?.refreshThumbnail()
            }
        }
    }

    private func exportSlowMotion(_ url: URL, fps: Int) {
        let asset = AVURLAsset(url: url)
        let comp = AVMutableComposition()
        func saveRaw() {
            PhotoSaver.saveVideo(url: url) { [weak self] _ in self?.refreshThumbnail() }
        }
        guard let src = asset.tracks(withMediaType: .video).first,
              let dst = comp.addMutableTrack(withMediaType: .video, preferredTrackID: kCMPersistentTrackID_Invalid) else {
            saveRaw(); return
        }
        let range = CMTimeRange(start: .zero, duration: asset.duration)
        do { try dst.insertTimeRange(range, of: src, at: .zero) } catch { saveRaw(); return }
        dst.preferredTransform = src.preferredTransform
        let actual = max(30, Int(src.nominalFrameRate.rounded()))
        let factor = Double(actual) / 30.0
        comp.scaleTimeRange(range, toDuration: CMTimeMultiplyByFloat64(asset.duration, multiplier: factor))
        guard let ex = AVAssetExportSession(asset: comp, presetName: AVAssetExportPresetHighestQuality) else { saveRaw(); return }
        let out = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".mov")
        ex.outputURL = out
        ex.outputFileType = .mov
        say("Memproses slo-mo…")
        ex.exportAsynchronously { [weak self] in
            if ex.status == .completed {
                try? FileManager.default.removeItem(at: url)
                PhotoSaver.saveVideo(url: out) { ok in
                    self?.say(ok ? "Slo-mo tersimpan" : "Gagal menyimpan slo-mo")
                    self?.refreshThumbnail()
                }
            } else {
                saveRaw()
            }
        }
    }
}

// MARK: - Bingkai video dan audio
extension CameraEngine: AVCaptureVideoDataOutputSampleBufferDelegate, AVCaptureAudioDataOutputSampleBufferDelegate {
    func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer, from connection: AVCaptureConnection) {
        if output === audioData {
            recorder?.appendAudio(sampleBuffer)
            return
        }
        guard output === videoData, let pb = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
        handleFrame(pb, pts: CMSampleBufferGetPresentationTimeStamp(sampleBuffer))
    }

    private func handleFrame(_ pb: CVPixelBuffer, pts: CMTime) {
        frameCount += 1
        let w = CVPixelBufferGetWidth(pb)
        let h = CVPixelBufferGetHeight(pb)

        if panoRunning {
            lastFramePB = pb
            pano.feed(pb)
        }

        let src = CIImage(cvPixelBuffer: pb)
        let graded = look.engine.apply(src, space: srgb)
        guard let outPB = previewPool.make(width: w, height: h) else { return }
        ciContext.render(graded, to: outPB, bounds: graded.extent, colorSpace: srgb)

        // Pratinjau (dengan overlay bila perlu)
        var showPB = outPB
        if overlaySnap.zebra || overlaySnap.peaking, let ov = overlayPool.make(width: w, height: h) {
            var img = graded
            if overlaySnap.peaking { img = Overlays.peaking(img) }
            if overlaySnap.zebra { img = Overlays.zebra(img) }
            ciContext.render(img, to: ov, bounds: img.extent, colorSpace: srgb)
            showPB = ov
        }
        if let layer = displayLayer, let sb = makeDisplaySampleBuffer(showPB) {
            if layer.status == .failed { layer.flush() }
            if layer.isReadyForMoreMediaData { layer.enqueue(sb) }
        }
        if overlaySnap.hist && frameCount % 4 == 0 { computeHistogram(outPB) }

        // Rekam
        if recorder == nil, let req = recordRequest {
            let hevc = true
            let fpsW = req.timelapse ? 30 : max(24, min(60, Int(round(1.0 / max(0.001, CMTimeGetSeconds(device?.activeVideoMinFrameDuration ?? CMTime(value: 1, timescale: 30)))))))
            let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".mov")
            recorder = try? MovieRecorder(url: url, width: w, height: h, fps: fpsW, withAudio: req.audio, hevc: hevc)
            if recorder == nil { recordRequest = nil; say("Tidak bisa memulai rekaman") }
        }
        if let rec = recorder, let req = recordRequest {
            var recPB = outPB
            if frontNoMirrorSnap {
                let flipped = graded.transformed(by: CGAffineTransform(scaleX: -1, y: 1))
                    .transformed(by: CGAffineTransform(translationX: graded.extent.width, y: 0))
                if let rp = recordPool.make(width: w, height: h) {
                    ciContext.render(flipped, to: rp, bounds: graded.extent, colorSpace: srgb)
                    recPB = rp
                }
            }
            if req.timelapse {
                if !tlLastPTS.isValid || CMTimeGetSeconds(CMTimeSubtract(pts, tlLastPTS)) >= tlIntervalSnap {
                    tlLastPTS = pts
                    rec.appendVideo(recPB, at: CMTime(value: tlFrame, timescale: 30))
                    tlFrame += 1
                }
            } else {
                rec.appendVideo(recPB, at: pts)
            }
        }
    }

    private func computeHistogram(_ pb: CVPixelBuffer) {
        CVPixelBufferLockBaseAddress(pb, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(pb, .readOnly) }
        guard let base = CVPixelBufferGetBaseAddress(pb) else { return }
        let bpr = CVPixelBufferGetBytesPerRow(pb)
        let w = CVPixelBufferGetWidth(pb)
        let h = CVPixelBufferGetHeight(pb)
        let ptr = base.assumingMemoryBound(to: UInt8.self)
        var bins = [Float](repeating: 0, count: 64)
        var y = 0
        while y < h {
            let row = ptr + y * bpr
            var x = 0
            while x < w {
                let b = Float(row[x * 4])
                let g = Float(row[x * 4 + 1])
                let r = Float(row[x * 4 + 2])
                let l = 0.2126 * r + 0.7152 * g + 0.0722 * b
                let idx = min(63, Int(l / 4))
                bins[idx] += 1
                x += 12
            }
            y += 12
        }
        let mx = max(bins.max() ?? 1, 1)
        let norm = bins.map { sqrtf($0 / mx) }
        DispatchQueue.main.async { self.histogram = norm }
    }
}
