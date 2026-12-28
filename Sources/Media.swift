import Foundation
import AVFoundation
import CoreImage
import CoreMedia
import Photos
import UIKit
import ImageIO

// MARK: - Pool buffer piksel

final class BufferPool {
    private var pool: CVPixelBufferPool?
    private var w = 0
    private var h = 0

    func make(width: Int, height: Int) -> CVPixelBuffer? {
        if pool == nil || w != width || h != height {
            w = width
            h = height
            let attrs: [String: Any] = [
                kCVPixelBufferPixelFormatTypeKey as String: Int(kCVPixelFormatType_32BGRA),
                kCVPixelBufferWidthKey as String: width,
                kCVPixelBufferHeightKey as String: height,
                kCVPixelBufferIOSurfacePropertiesKey as String: [String: Any]()
            ]
            var p: CVPixelBufferPool?
            CVPixelBufferPoolCreate(kCFAllocatorDefault, nil, attrs as CFDictionary, &p)
            pool = p
        }
        guard let pool = pool else { return nil }
        var pb: CVPixelBuffer?
        let st = CVPixelBufferPoolCreatePixelBuffer(kCFAllocatorDefault, pool, &pb)
        return st == kCVReturnSuccess ? pb : nil
    }
}

func makeDisplaySampleBuffer(_ pb: CVPixelBuffer) -> CMSampleBuffer? {
    var fmt: CMVideoFormatDescription?
    CMVideoFormatDescriptionCreateForImageBuffer(allocator: kCFAllocatorDefault, imageBuffer: pb, formatDescriptionOut: &fmt)
    guard let f = fmt else { return nil }
    var timing = CMSampleTimingInfo(duration: CMTime.invalid,
                                    presentationTimeStamp: CMClockGetTime(CMClockGetHostTimeClock()),
                                    decodeTimeStamp: CMTime.invalid)
    var sb: CMSampleBuffer?
    CMSampleBufferCreateReadyWithImageBuffer(allocator: kCFAllocatorDefault, imageBuffer: pb, formatDescription: f, sampleTiming: &timing, sampleBufferOut: &sb)
    guard let buf = sb else { return nil }
    if let arr = CMSampleBufferGetSampleAttachmentsArray(buf, createIfNecessary: true), CFArrayGetCount(arr) > 0 {
        let dict = unsafeBitCast(CFArrayGetValueAtIndex(arr, 0), to: CFMutableDictionary.self)
        CFDictionarySetValue(dict,
                             Unmanaged.passUnretained(kCMSampleAttachmentKey_DisplayImmediately).toOpaque(),
                             Unmanaged.passUnretained(kCFBooleanTrue).toOpaque())
    }
    return buf
}

// MARK: - Perekam video (jalur LUT/Log/selang waktu)

final class MovieRecorder {
    let url: URL
    private let writer: AVAssetWriter
    private let vInput: AVAssetWriterInput
    private let adaptor: AVAssetWriterInputPixelBufferAdaptor
    private var aInput: AVAssetWriterInput?
    private var started = false
    private let lock = NSLock()

    init(url: URL, width: Int, height: Int, fps: Int, withAudio: Bool, hevc: Bool) throws {
        self.url = url
        try? FileManager.default.removeItem(at: url)
        writer = try AVAssetWriter(outputURL: url, fileType: .mov)
        let bitrate = Int(Double(width * height) * Double(fps) * (hevc ? 0.18 : 0.26))
        var compression: [String: Any] = [
            AVVideoAverageBitRateKey: bitrate,
            AVVideoExpectedSourceFrameRateKey: fps
        ]
        if !hevc { compression[AVVideoProfileLevelKey] = AVVideoProfileLevelH264HighAutoLevel }
        let settings: [String: Any] = [
            AVVideoCodecKey: hevc ? AVVideoCodecType.hevc : AVVideoCodecType.h264,
            AVVideoWidthKey: width,
            AVVideoHeightKey: height,
            AVVideoCompressionPropertiesKey: compression,
            AVVideoColorPropertiesKey: [
                AVVideoColorPrimariesKey: AVVideoColorPrimaries_ITU_R_709_2,
                AVVideoTransferFunctionKey: AVVideoTransferFunction_ITU_R_709_2,
                AVVideoYCbCrMatrixKey: AVVideoYCbCrMatrix_ITU_R_709_2
            ]
        ]
        vInput = AVAssetWriterInput(mediaType: .video, outputSettings: settings)
        vInput.expectsMediaDataInRealTime = true
        adaptor = AVAssetWriterInputPixelBufferAdaptor(
            assetWriterInput: vInput,
            sourcePixelBufferAttributes: [
                kCVPixelBufferPixelFormatTypeKey as String: Int(kCVPixelFormatType_32BGRA),
                kCVPixelBufferWidthKey as String: width,
                kCVPixelBufferHeightKey as String: height
            ])
        if writer.canAdd(vInput) { writer.add(vInput) }
        if withAudio {
            let a = AVAssetWriterInput(mediaType: .audio, outputSettings: [
                AVFormatIDKey: kAudioFormatMPEG4AAC,
                AVNumberOfChannelsKey: 1,
                AVSampleRateKey: 44100,
                AVEncoderBitRateKey: 128000
            ])
            a.expectsMediaDataInRealTime = true
            if writer.canAdd(a) { writer.add(a); aInput = a }
        }
    }

    func appendVideo(_ pb: CVPixelBuffer, at pts: CMTime) {
        lock.lock()
        defer { lock.unlock() }
        if !started {
            guard writer.startWriting() else { return }
            writer.startSession(atSourceTime: pts)
            started = true
        }
        guard writer.status == .writing else { return }
        if vInput.isReadyForMoreMediaData {
            adaptor.append(pb, withPresentationTime: pts)
        }
    }

    func appendAudio(_ sb: CMSampleBuffer) {
        lock.lock()
        defer { lock.unlock() }
        guard started, writer.status == .writing, let a = aInput, a.isReadyForMoreMediaData else { return }
        a.append(sb)
    }

    func finish(_ completion: @escaping (URL?) -> Void) {
        lock.lock()
        let wasStarted = started
        lock.unlock()
        guard wasStarted else {
            writer.cancelWriting()
            completion(nil)
            return
        }
        vInput.markAsFinished()
        aInput?.markAsFinished()
        writer.finishWriting { [weak self] in
            guard let self = self else { completion(nil); return }
            completion(self.writer.status == .completed ? self.url : nil)
        }
    }
}

// MARK: - Simpan ke Foto

enum PhotoSaver {
    static func requestAccess(_ done: @escaping (Bool) -> Void) {
        PHPhotoLibrary.requestAuthorization(for: .readWrite) { s in
            DispatchQueue.main.async { done(s == .authorized || s == .limited) }
        }
    }

    static func savePhoto(data: Data, _ done: @escaping (Bool) -> Void) {
        PHPhotoLibrary.shared().performChanges({
            let r = PHAssetCreationRequest.forAsset()
            r.addResource(with: .photo, data: data, options: nil)
        }, completionHandler: { ok, _ in done(ok) })
    }

    static func saveLive(photoData: Data, movieURL: URL, _ done: @escaping (Bool) -> Void) {
        let photoURL = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".heic")
        do { try photoData.write(to: photoURL) } catch { done(false); return }
        PHPhotoLibrary.shared().performChanges({
            let r = PHAssetCreationRequest.forAsset()
            let o = PHAssetResourceCreationOptions()
            o.shouldMoveFile = true
            r.addResource(with: .photo, fileURL: photoURL, options: o)
            let o2 = PHAssetResourceCreationOptions()
            o2.shouldMoveFile = true
            r.addResource(with: .pairedVideo, fileURL: movieURL, options: o2)
        }, completionHandler: { ok, _ in done(ok) })
    }

    static func saveVideo(url: URL, _ done: @escaping (Bool) -> Void) {
        PHPhotoLibrary.shared().performChanges({
            PHAssetChangeRequest.creationRequestForAssetFromVideo(atFileURL: url)
        }, completionHandler: { ok, _ in
            try? FileManager.default.removeItem(at: url)
            done(ok)
        })
    }

    static func latestThumbnail(_ done: @escaping (UIImage?) -> Void) {
        let st = PHPhotoLibrary.authorizationStatus(for: .readWrite)
        guard st == .authorized || st == .limited else { done(nil); return }
        let opt = PHFetchOptions()
        opt.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: false)]
        opt.fetchLimit = 1
        let res = PHAsset.fetchAssets(with: opt)
        guard let asset = res.firstObject else { done(nil); return }
        let ro = PHImageRequestOptions()
        ro.deliveryMode = .opportunistic
        ro.resizeMode = .fast
        PHImageManager.default().requestImage(for: asset, targetSize: CGSize(width: 160, height: 160), contentMode: .aspectFill, options: ro) { img, _ in
            DispatchQueue.main.async { done(img) }
        }
    }
}

// MARK: - Pengodean gambar yang sudah diberi gaya (metadata asli dipertahankan)

func encodeStill(_ ci: CIImage, original: Data, heif: Bool, space: CGColorSpace, context: CIContext) -> Data? {
    guard let cg = context.createCGImage(ci, from: ci.extent, format: .RGBA8, colorSpace: space) else { return nil }

    func write(_ type: String, _ quality: Double) -> Data? {
        let out = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(out, type as CFString, 1, nil) else { return nil }
        var props: [CFString: Any] = [:]
        if let src = CGImageSourceCreateWithData(original as CFData, nil),
           let meta = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any] {
            for (k, v) in meta { props[k] = v }
            props[kCGImagePropertyOrientation] = 1
            props.removeValue(forKey: kCGImagePropertyPixelWidth)
            props.removeValue(forKey: kCGImagePropertyPixelHeight)
            if var tiff = props[kCGImagePropertyTIFFDictionary] as? [CFString: Any] {
                tiff[kCGImagePropertyTIFFOrientation] = 1
                props[kCGImagePropertyTIFFDictionary] = tiff
            }
        }
        props[kCGImageDestinationLossyCompressionQuality] = quality
        CGImageDestinationAddImage(dest, cg, props as CFDictionary)
        guard CGImageDestinationFinalize(dest) else { return nil }
        return out as Data
    }

    if heif, let d = write("public.heic", 0.95) { return d }
    return write("public.jpeg", 0.95)
}
