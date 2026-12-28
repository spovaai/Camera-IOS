import Foundation
import CoreImage
import simd
import SwiftUI

// MARK: - Dasar warna (semua titik-per-titik, dipakai untuk preview, foto, dan video)

typealias RGB = SIMD3<Float>

@inline(__always) func clamp01(_ v: RGB) -> RGB {
    return RGB(min(max(v.x, 0), 1), min(max(v.y, 0), 1), min(max(v.z, 0), 1))
}
@inline(__always) func luma709(_ c: RGB) -> Float {
    return 0.2126 * c.x + 0.7152 * c.y + 0.0722 * c.z
}
func powRGB(_ c: RGB, _ e: Float) -> RGB {
    return RGB(powf(max(c.x, 0), e), powf(max(c.y, 0), e), powf(max(c.z, 0), e))
}
func satAdjust(_ c: RGB, _ s: Float) -> RGB {
    let l = luma709(c)
    let g = RGB(l, l, l)
    return g + (c - g) * s
}
func smooth01(_ x: Float) -> Float {
    let t = min(max(x, 0), 1)
    return t * t * (3 - 2 * t)
}

struct LookParams {
    var exposure: Float = 0
    var contrast: Float = 1
    var saturation: Float = 1
    var vibrance: Float = 0
    var warmth: Float = 0
    var tintGM: Float = 0
    var fade: Float = 0
    var gamma: Float = 1
    var shadowTint = RGB(0, 0, 0)
    var highlightTint = RGB(0, 0, 0)
    var splitAmount: Float = 0
    var mono = false
    var monoTone = RGB(1, 1, 1)
    var highlightRoll: Float = 0
}

func rollHighlight(_ x: Float, _ amount: Float) -> Float {
    let knee: Float = 0.72
    if x <= knee { return x }
    let t = (x - knee) / (1 - knee)
    let compressed = knee + (1 - knee) * (1 - powf(1 - min(t, 1.5), 1 + amount * 1.2))
    return x * (1 - amount) + compressed * amount
}

func gradePixel(_ input: RGB, _ p: LookParams) -> RGB {
    var c = input
    if p.exposure != 0 { c = c * powf(2, p.exposure) }
    c = clamp01(c)
    if p.gamma != 1 { c = powRGB(c, 1 / p.gamma) }
    if p.warmth != 0 || p.tintGM != 0 {
        c = RGB(c.x * (1 + 0.14 * p.warmth),
                c.y * (1 - 0.07 * p.tintGM),
                c.z * (1 - 0.16 * p.warmth))
        c = clamp01(c)
    }
    if p.mono {
        let l = luma709(c)
        c = RGB(l, l, l)
    }
    if p.highlightRoll > 0 {
        c = RGB(rollHighlight(c.x, p.highlightRoll),
                rollHighlight(c.y, p.highlightRoll),
                rollHighlight(c.z, p.highlightRoll))
    }
    if p.contrast != 1 {
        c = (c - RGB(0.46, 0.46, 0.46)) * p.contrast + RGB(0.46, 0.46, 0.46)
        c = clamp01(c)
    }
    if !p.mono {
        var s = p.saturation
        if p.vibrance != 0 {
            let mx = max(c.x, max(c.y, c.z))
            let mn = min(c.x, min(c.y, c.z))
            s = s * (1 + p.vibrance * (1 - (mx - mn)))
        }
        c = satAdjust(c, s)
    }
    if p.splitAmount != 0 {
        let w = smooth01(luma709(c))
        c = c + (p.shadowTint * (1 - w) + p.highlightTint * w) * p.splitAmount
    }
    if p.fade > 0 {
        c = c * (1 - p.fade) + RGB(p.fade, p.fade, p.fade)
    }
    if p.mono {
        c = c * p.monoTone
    }
    return clamp01(c)
}

func lp(_ f: (inout LookParams) -> Void) -> LookParams {
    var p = LookParams()
    f(&p)
    return p
}

// MARK: - Gaya foto (Photographic Styles)

struct StyleDef {
    let name: String
    let base: LookParams
}

enum Styles {
    static let all: [StyleDef] = [
        StyleDef(name: "STANDAR", base: LookParams()),
        StyleDef(name: "CERAH", base: lp { $0.saturation = 1.2; $0.vibrance = 0.3; $0.contrast = 1.08; $0.exposure = 0.05 }),
        StyleDef(name: "NATURAL", base: lp { $0.saturation = 0.95; $0.contrast = 1.03; $0.warmth = 0.04; $0.highlightRoll = 0.2 }),
        StyleDef(name: "BERKILAU", base: lp {
            $0.exposure = 0.14; $0.contrast = 0.94; $0.saturation = 1.05; $0.fade = 0.03
            $0.highlightTint = RGB(0.05, 0.03, 0.0); $0.shadowTint = RGB(0.0, 0.01, 0.03); $0.splitAmount = 1; $0.highlightRoll = 0.3 }),
        StyleDef(name: "DRAMATIS", base: lp {
            $0.contrast = 1.28; $0.saturation = 0.9; $0.exposure = -0.18
            $0.shadowTint = RGB(-0.02, 0.0, 0.04); $0.highlightTint = RGB(0.03, 0.01, -0.02); $0.splitAmount = 1 }),
        StyleDef(name: "TENANG", base: lp {
            $0.saturation = 0.72; $0.contrast = 0.94; $0.fade = 0.05; $0.warmth = -0.15
            $0.shadowTint = RGB(-0.01, 0.01, 0.03); $0.splitAmount = 1 }),
        StyleDef(name: "NYAMAN", base: lp {
            $0.warmth = 0.4; $0.saturation = 1.06; $0.fade = 0.04; $0.contrast = 1.02
            $0.shadowTint = RGB(0.03, 0.01, -0.01); $0.highlightTint = RGB(0.04, 0.02, -0.02); $0.splitAmount = 1 }),
        StyleDef(name: "ETERIK", base: lp {
            $0.exposure = 0.22; $0.saturation = 0.85; $0.fade = 0.07; $0.contrast = 0.9; $0.warmth = -0.05
            $0.highlightTint = RGB(0.04, 0.02, 0.05); $0.shadowTint = RGB(0.02, 0.01, 0.04); $0.splitAmount = 1; $0.highlightRoll = 0.4 }),
        StyleDef(name: "B&W LEMBUT", base: lp {
            $0.mono = true; $0.contrast = 0.9; $0.fade = 0.06; $0.exposure = 0.03 }),
        StyleDef(name: "B&W TAJAM", base: lp {
            $0.mono = true; $0.contrast = 1.45; $0.exposure = -0.06 })
    ]

    static func params(style: Int, tone: Float, color: Float, palette: Float) -> LookParams {
        let def = all[max(0, min(style, all.count - 1))]
        var p = def.base
        let pal = max(0, min(palette, 100)) / 100
        p.splitAmount *= pal
        p.warmth *= pal
        p.fade *= pal
        p.tintGM *= pal
        p.saturation = 1 + (p.saturation - 1) * pal
        p.vibrance *= pal
        p.contrast = 1 + (p.contrast - 1) * pal
        p.exposure *= pal
        let t = tone / 100
        let c = color / 100
        p.exposure += t * 0.5
        p.contrast += t * 0.14
        p.saturation *= max(0.05, 1 + c * 0.75)
        p.vibrance += c * 0.1
        return p
    }
}

// MARK: - Preset LUT bergaya film/estetik (dibuat dari rumus, tanpa file)

struct PresetDef {
    let name: String
    let params: LookParams
}

enum Presets {
    static let all: [PresetDef] = [
        PresetDef(name: "Teal & Orange", params: lp {
            $0.contrast = 1.15; $0.saturation = 1.1
            $0.shadowTint = RGB(-0.05, 0.02, 0.07); $0.highlightTint = RGB(0.07, 0.02, -0.06); $0.splitAmount = 1 }),
        PresetDef(name: "Kodak Portra", params: lp {
            $0.exposure = 0.1; $0.contrast = 0.95; $0.saturation = 0.9; $0.warmth = 0.15; $0.fade = 0.04; $0.vibrance = 0.1
            $0.highlightTint = RGB(0.03, 0.015, -0.01); $0.shadowTint = RGB(0.0, 0.01, 0.02); $0.splitAmount = 1 }),
        PresetDef(name: "Kodak Gold", params: lp {
            $0.warmth = 0.32; $0.saturation = 1.15; $0.contrast = 1.05; $0.fade = 0.03
            $0.highlightTint = RGB(0.05, 0.03, -0.03); $0.splitAmount = 1 }),
        PresetDef(name: "Fuji Velvia", params: lp {
            $0.contrast = 1.2; $0.saturation = 1.35; $0.vibrance = 0.1
            $0.shadowTint = RGB(-0.01, 0.0, 0.02); $0.splitAmount = 1 }),
        PresetDef(name: "CineStill 800T", params: lp {
            $0.warmth = -0.1; $0.saturation = 1.05; $0.contrast = 1.05; $0.fade = 0.03; $0.highlightRoll = 0.3
            $0.shadowTint = RGB(-0.03, 0.03, 0.06); $0.highlightTint = RGB(0.07, 0.0, -0.02); $0.splitAmount = 1 }),
        PresetDef(name: "Sinema Dingin", params: lp {
            $0.warmth = -0.4; $0.saturation = 0.9; $0.contrast = 1.08
            $0.shadowTint = RGB(-0.02, 0.0, 0.05); $0.splitAmount = 1 }),
        PresetDef(name: "Golden Hour", params: lp {
            $0.warmth = 0.5; $0.exposure = 0.05; $0.saturation = 1.1; $0.contrast = 1.05
            $0.highlightTint = RGB(0.06, 0.03, -0.04); $0.splitAmount = 1 }),
        PresetDef(name: "Bleach Bypass", params: lp { $0.saturation = 0.45; $0.contrast = 1.35; $0.exposure = -0.05 }),
        PresetDef(name: "Film Matte", params: lp { $0.fade = 0.12; $0.contrast = 1.05; $0.saturation = 0.95 }),
        PresetDef(name: "Vintage Fade", params: lp {
            $0.fade = 0.1; $0.contrast = 0.92; $0.saturation = 0.85; $0.warmth = 0.25
            $0.shadowTint = RGB(0.03, 0.02, -0.01); $0.splitAmount = 1 }),
        PresetDef(name: "Pastel Aesthetic", params: lp {
            $0.exposure = 0.15; $0.contrast = 0.85; $0.saturation = 0.8; $0.fade = 0.08; $0.gamma = 1.1
            $0.highlightTint = RGB(0.04, 0.01, 0.03); $0.shadowTint = RGB(0.02, 0.0, 0.03); $0.splitAmount = 1 }),
        PresetDef(name: "Matcha Moody", params: lp {
            $0.saturation = 0.85; $0.contrast = 1.1; $0.exposure = -0.1; $0.warmth = 0.05; $0.fade = 0.03
            $0.shadowTint = RGB(-0.03, 0.03, 0.0); $0.splitAmount = 1 }),
        PresetDef(name: "Cyberpunk", params: lp {
            $0.contrast = 1.15; $0.saturation = 1.25
            $0.shadowTint = RGB(0.06, -0.02, 0.06); $0.highlightTint = RGB(-0.03, 0.04, 0.06); $0.splitAmount = 1.2 }),
        PresetDef(name: "Noir B&W", params: lp { $0.mono = true; $0.contrast = 1.35; $0.fade = 0.02 }),
        PresetDef(name: "Sepia", params: lp { $0.mono = true; $0.contrast = 1.05; $0.monoTone = RGB(1.08, 0.92, 0.68) })
    ]
}

// MARK: - Log buatan (kurva datar, BUKAN S-Log/V-Log asli)

func logPixel(_ input: RGB) -> RGB {
    var c = input
    c = RGB(0.5, 0.5, 0.5) + (c - RGB(0.5, 0.5, 0.5)) * 0.6
    c = satAdjust(c, 0.75)
    return clamp01(c)
}

// MARK: - Kubus warna (CIColorCubeWithColorSpace)

func buildCube(size n: Int, _ f: (RGB) -> RGB) -> Data {
    var data = [Float](repeating: 0, count: n * n * n * 4)
    let inv = 1 / Float(n - 1)
    var i = 0
    for b in 0..<n {
        for g in 0..<n {
            for r in 0..<n {
                let o = f(RGB(Float(r) * inv, Float(g) * inv, Float(b) * inv))
                data[i] = o.x
                data[i + 1] = o.y
                data[i + 2] = o.z
                data[i + 3] = 1
                i += 4
            }
        }
    }
    return data.withUnsafeBufferPointer { Data(buffer: $0) }
}

/// Mengurai berkas .cube 3D (LUT_3D_SIZE) menjadi data kubus. Mengembalikan nil jika format tidak cocok.
func parseCubeFile(_ text: String) -> (Data, Int)? {
    var size = 0
    var values = [Float]()
    for raw in text.components(separatedBy: .newlines) {
        let line = raw.trimmingCharacters(in: .whitespaces)
        if line.isEmpty || line.hasPrefix("#") { continue }
        if line.hasPrefix("LUT_3D_SIZE") {
            let parts = line.split(separator: " ")
            if parts.count >= 2, let n = Int(parts[1]) { size = n }
            continue
        }
        if line.hasPrefix("TITLE") || line.hasPrefix("DOMAIN") || line.hasPrefix("LUT_1D") { continue }
        let nums = line.split(whereSeparator: { $0 == " " || $0 == "\t" }).compactMap { Float($0) }
        if nums.count == 3 {
            values.append(nums[0]); values.append(nums[1]); values.append(nums[2]); values.append(1)
        }
    }
    guard size >= 2, size <= 65, values.count == size * size * size * 4 else { return nil }
    let d = values.withUnsafeBufferPointer { Data(buffer: $0) }
    return (d, size)
}

// MARK: - Mesin tampilan: dipakai preview, foto (baked), dan video

final class LookEngine {
    static let cubeSize = 33
    private let lock = NSLock()
    private var funcCube: Data?
    private var importedCube: (Data, Int)?
    private(set) var isActive = false

    /// Atur ulang kubus fungsi. Panggil dari thread mana pun.
    func update(style: Int, tone: Float, color: Float, palette: Float, preset: Int, logOn: Bool, hasImported: Bool) {
        var newCube: Data? = nil
        let styleIdentity = (style == 0 && tone == 0 && color == 0)
        if logOn {
            newCube = buildCube(size: LookEngine.cubeSize) { logPixel($0) }
        } else if !(styleIdentity && preset < 0) {
            let sp = Styles.params(style: style, tone: tone, color: color, palette: palette)
            let pp: LookParams? = (preset >= 0 && preset < Presets.all.count) ? Presets.all[preset].params : nil
            newCube = buildCube(size: LookEngine.cubeSize) { c in
                var o = c
                if !styleIdentity { o = gradePixel(o, sp) }
                if let pp = pp { o = gradePixel(o, pp) }
                return o
            }
        }
        lock.lock()
        funcCube = newCube
        isActive = (newCube != nil) || (hasImported && importedCube != nil)
        lock.unlock()
    }

    func setImported(_ cube: (Data, Int)?) {
        lock.lock()
        importedCube = cube
        isActive = (funcCube != nil) || (cube != nil)
        lock.unlock()
    }

    func apply(_ image: CIImage, space: CGColorSpace) -> CIImage {
        lock.lock()
        let fc = funcCube
        let ic = importedCube
        lock.unlock()
        var out = image
        if let fc = fc, let f = CIFilter(name: "CIColorCubeWithColorSpace") {
            f.setValue(out, forKey: kCIInputImageKey)
            f.setValue(LookEngine.cubeSize, forKey: "inputCubeDimension")
            f.setValue(fc, forKey: "inputCubeData")
            f.setValue(space, forKey: "inputColorSpace")
            if let o = f.outputImage { out = o }
        }
        if let ic = ic, let f = CIFilter(name: "CIColorCubeWithColorSpace") {
            f.setValue(out, forKey: kCIInputImageKey)
            f.setValue(ic.1, forKey: "inputCubeDimension")
            f.setValue(ic.0, forKey: "inputCubeData")
            f.setValue(space, forKey: "inputColorSpace")
            if let o = f.outputImage { out = o }
        }
        return out.cropped(to: image.extent)
    }
}

// MARK: - Overlay pratinjau (tidak ikut tersimpan)

enum Overlays {
    /// Peringatan terlalu terang (zebra sederhana, warna magenta).
    static func zebra(_ img: CIImage) -> CIImage {
        let k: CGFloat = 18
        guard let m = CIFilter(name: "CIColorMatrix") else { return img }
        m.setValue(img, forKey: kCIInputImageKey)
        m.setValue(CIVector(x: 0, y: 0, z: 0, w: 0), forKey: "inputRVector")
        m.setValue(CIVector(x: 0, y: 0, z: 0, w: 0), forKey: "inputGVector")
        m.setValue(CIVector(x: 0, y: 0, z: 0, w: 0), forKey: "inputBVector")
        m.setValue(CIVector(x: 0.2126 * k, y: 0.7152 * k, z: 0.0722 * k, w: 0), forKey: "inputAVector")
        m.setValue(CIVector(x: 1, y: 0.1, z: 0.7, w: -0.93 * k), forKey: "inputBiasVector")
        guard let o = m.outputImage?.applyingFilter("CIColorClamp") else { return img }
        return o.cropped(to: img.extent).composited(over: img)
    }

    /// Focus peaking: tepi tajam diwarnai hijau.
    static func peaking(_ img: CIImage) -> CIImage {
        let gray = img.applyingFilter("CIColorControls", parameters: [kCIInputSaturationKey: 0.0])
        let edges = gray.applyingFilter("CIEdges", parameters: [kCIInputIntensityKey: 7.0])
        guard let m = CIFilter(name: "CIColorMatrix") else { return img }
        m.setValue(edges, forKey: kCIInputImageKey)
        m.setValue(CIVector(x: 0, y: 0, z: 0, w: 0), forKey: "inputRVector")
        m.setValue(CIVector(x: 0, y: 0, z: 0, w: 0), forKey: "inputGVector")
        m.setValue(CIVector(x: 0, y: 0, z: 0, w: 0), forKey: "inputBVector")
        m.setValue(CIVector(x: 3.0, y: 0, z: 0, w: 0), forKey: "inputAVector")
        m.setValue(CIVector(x: 0.1, y: 1, z: 0.2, w: -0.35), forKey: "inputBiasVector")
        guard let o = m.outputImage?.applyingFilter("CIColorClamp") else { return img }
        return o.cropped(to: img.extent).composited(over: img)
    }
}
