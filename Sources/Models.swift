import SwiftUI
import AVFoundation
import CoreImage

enum CamMode: String, CaseIterable, Identifiable {
    case timelapse = "SELANG WAKTU"
    case slomo = "SLO-MO"
    case video = "VIDEO"
    case photo = "FOTO"
    case portrait = "POTRET"
    case pano = "PANO"
    var id: String { rawValue }
    var isStill: Bool { self == .photo || self == .portrait }
}

enum FlashOpt: String, CaseIterable {
    case auto, on, off
    var av: AVCaptureDevice.FlashMode {
        switch self {
        case .auto: return .auto
        case .on: return .on
        case .off: return .off
        }
    }
    var label: String {
        switch self {
        case .auto: return "OTOMATIS"
        case .on: return "NYALA"
        case .off: return "MATI"
        }
    }
    var icon: String {
        switch self {
        case .auto: return "bolt.badge.a.fill"
        case .on: return "bolt.fill"
        case .off: return "bolt.slash.fill"
        }
    }
    var next: FlashOpt {
        switch self {
        case .auto: return .on
        case .on: return .off
        case .off: return .auto
        }
    }
}

enum AspectOpt: String, CaseIterable {
    case r43 = "4:3", r11 = "1:1", r169 = "16:9"
    /// lebar / tinggi dalam orientasi potret
    var ratio: CGFloat {
        switch self {
        case .r43: return 3.0 / 4.0
        case .r11: return 1.0
        case .r169: return 9.0 / 16.0
        }
    }
    var next: AspectOpt {
        switch self {
        case .r43: return .r11
        case .r11: return .r169
        case .r169: return .r43
        }
    }
}

enum LightingFX: String, CaseIterable, Identifiable {
    case natural = "Cahaya Alami"
    case studio = "Cahaya Studio"
    case contour = "Cahaya Kontur"
    case stage = "Cahaya Panggung"
    case stageMono = "Panggung Mono"
    case highKeyMono = "High-Key Mono"
    var id: String { rawValue }
}

enum VideoRes: String, CaseIterable {
    case hd = "HD", uhd = "4K"
    var width: Int32 { self == .hd ? 1920 : 3840 }
    var height: Int32 { self == .hd ? 1080 : 2160 }
}

struct LensOption: Identifiable, Equatable {
    let id = UUID()
    let label: String
    let zoomFactor: CGFloat
}

/// Pengaturan aplikasi (disimpan di UserDefaults).
final class Prefs: ObservableObject {
    private let d = UserDefaults.standard
    @Published var showGrid: Bool { didSet { d.set(showGrid, forKey: "showGrid") } }
    @Published var showLevel: Bool { didSet { d.set(showLevel, forKey: "showLevel") } }
    @Published var mirrorFront: Bool { didSet { d.set(mirrorFront, forKey: "mirrorFront") } }
    @Published var preserve: Bool { didSet { d.set(preserve, forKey: "preserve") } }
    @Published var fastShooting: Bool { didSet { d.set(fastShooting, forKey: "fastShooting") } }
    @Published var useHEIF: Bool { didSet { d.set(useHEIF, forKey: "useHEIF") } }
    @Published var showHistogram: Bool { didSet { d.set(showHistogram, forKey: "showHistogram") } }
    @Published var showZebra: Bool { didSet { d.set(showZebra, forKey: "showZebra") } }
    @Published var showPeaking: Bool { didSet { d.set(showPeaking, forKey: "showPeaking") } }

    init() {
        let u = UserDefaults.standard
        showGrid = u.object(forKey: "showGrid") as? Bool ?? true
        showLevel = u.object(forKey: "showLevel") as? Bool ?? true
        mirrorFront = u.object(forKey: "mirrorFront") as? Bool ?? false
        preserve = u.object(forKey: "preserve") as? Bool ?? true
        fastShooting = u.object(forKey: "fastShooting") as? Bool ?? false
        useHEIF = u.object(forKey: "useHEIF") as? Bool ?? true
        showHistogram = u.object(forKey: "showHistogram") as? Bool ?? false
        showZebra = u.object(forKey: "showZebra") as? Bool ?? false
        showPeaking = u.object(forKey: "showPeaking") as? Bool ?? false
    }
}

/// Status tampilan/gaya yang sedang dipilih. Satu sumber kebenaran untuk preview, foto, dan video.
final class LookState: ObservableObject {
    let engine = LookEngine()
    @Published var styleIndex: Int = 0 { didSet { rebuild() } }
    @Published var tone: Double = 0 { didSet { rebuild() } }
    @Published var color: Double = 0 { didSet { rebuild() } }
    @Published var palette: Double = 100 { didSet { rebuild() } }
    @Published var presetIndex: Int = -1 { didSet { rebuild() } }
    @Published var logOn: Bool = false { didSet { rebuild() } }
    @Published var importedName: String? = nil
    @Published var isActive: Bool = false

    private let queue = DispatchQueue(label: "look.rebuild", qos: .userInitiated)
    private var generation = 0

    func rebuild() {
        generation += 1
        let gen = generation
        let s = styleIndex, t = Float(tone), c = Float(color), p = Float(palette), pr = presetIndex, lg = logOn
        let imp = (importedName != nil)
        queue.async { [weak self] in
            guard let self = self else { return }
            if gen != self.generation { return }
            self.engine.update(style: s, tone: t, color: c, palette: p, preset: pr, logOn: lg, hasImported: imp)
            let act = self.engine.isActive
            DispatchQueue.main.async { self.isActive = act }
        }
    }

    func resetAdjust() {
        tone = 0
        color = 0
        palette = 100
    }

    func importCube(url: URL) -> Bool {
        let ok = url.startAccessingSecurityScopedResource()
        defer { if ok { url.stopAccessingSecurityScopedResource() } }
        guard let text = try? String(contentsOf: url, encoding: .utf8),
              let cube = parseCubeFile(text) else { return false }
        engine.setImported(cube)
        importedName = url.deletingPathExtension().lastPathComponent
        isActive = true
        return true
    }

    func clearImported() {
        engine.setImported(nil)
        importedName = nil
        rebuild()
    }

    var styleName: String { Styles.all[styleIndex].name }
}
