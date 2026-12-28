import SwiftUI
import AVFoundation
import UniformTypeIdentifiers

enum Panel { case none, menu, style, lut, pro, ev, lighting }

struct CameraView: View {
    @ObservedObject var engine: CameraEngine
    @ObservedObject var look: LookState
    @ObservedObject var prefs: Prefs
    @State private var panel: Panel = .none
    @State private var showSettings = false
    @State private var pinching = false

    private var previewAspect: CGFloat { engine.mode.isStill ? 3.0 / 4.0 : 9.0 / 16.0 }

    var body: some View {
        ZStack {
            Color.black
            VStack(spacing: 0) {
                Spacer().frame(height: 52)
                TopBar(engine: engine, prefs: prefs, panel: $panel)
                    .frame(height: 44)
                ZStack {
                    CameraPreview(engine: engine)
                    overlays
                    interactionLayer
                }
                .aspectRatio(previewAspect, contentMode: .fit)
                .clipped()
                .overlay(alignment: .topLeading) {
                    if prefs.showHistogram { HistogramView(bins: engine.histogram).padding(8) }
                }
                .overlay(alignment: .bottom) { lensBar }
                .overlay(alignment: .top) { panoStrip }
                .overlay { countdownView }
                Spacer(minLength: 0)
                bottomArea
            }
            if let t = engine.toast {
                VStack {
                    Text(t)
                        .font(.system(size: 13, weight: .semibold))
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 14).padding(.vertical, 8)
                        .background(Color.black.opacity(0.75))
                        .clipShape(Capsule())
                        .padding(.top, 108)
                    Spacer()
                }
                .padding(.horizontal, 24)
                .allowsHitTesting(false)
                .transition(.opacity)
            }
            if panel == .menu {
                MenuGrid(engine: engine, look: look, prefs: prefs, panel: $panel, showSettings: $showSettings)
                    .padding(.top, 100)
                    .padding(.horizontal, 14)
                    .frame(maxHeight: .infinity, alignment: .top)
                    .transition(.opacity)
            }
        }
        .animation(.easeInOut(duration: 0.2), value: panel)
        .animation(.easeInOut(duration: 0.2), value: engine.toast)
        .sheet(isPresented: $showSettings) { SettingsView(prefs: prefs, engine: engine) }
        .onChange(of: look.isActive) { engine.lookChanged() }
        .onChange(of: prefs.showZebra) { engine.updateOverlaySnapshot() }
        .onChange(of: prefs.showPeaking) { engine.updateOverlaySnapshot() }
        .onChange(of: prefs.showHistogram) { engine.updateOverlaySnapshot() }
        .onChange(of: engine.mode) { panel = .none }
        .onAppear { engine.updateOverlaySnapshot() }
    }

    // MARK: Lapisan di atas pratinjau
    @ViewBuilder private var overlays: some View {
        if prefs.showGrid && engine.mode != .pano { GridLines() }
        if prefs.showLevel && engine.mode != .pano { LevelLine(roll: engine.rollDeg) }
        if engine.mode.isStill && engine.aspect != .r43 { AspectMask(aspect: engine.aspect) }
        if engine.mode == .pano { panoGuide }
        if engine.mode == .portrait {
            VStack {
                Text("\(engine.lighting.rawValue)  ƒ\(String(format: "%.1f", engine.aperture))")
                    .font(.system(size: 12, weight: .bold))
                    .padding(.horizontal, 10).padding(.vertical, 4)
                    .background(Color.yellow)
                    .foregroundColor(.black)
                    .clipShape(Capsule())
                    .padding(.top, 10)
                Spacer()
            }
            .allowsHitTesting(false)
        }
        if let p = engine.focusPoint {
            Rectangle()
                .stroke(Color.yellow, lineWidth: 1.5)
                .frame(width: 74, height: 74)
                .position(p)
                .overlay(alignment: .center) {
                    if engine.focusLocked {
                        Text("KUNCI AE/AF")
                            .font(.system(size: 10, weight: .bold))
                            .foregroundColor(.yellow)
                            .position(x: p.x, y: p.y + 54)
                    }
                }
                .allowsHitTesting(false)
        }
        if look.isActive && engine.mode != .pano && engine.mode != .slomo {
            VStack {
                Spacer()
                HStack {
                    Text(lookBadge)
                        .font(.system(size: 11, weight: .bold))
                        .padding(.horizontal, 8).padding(.vertical, 3)
                        .background(Color.black.opacity(0.55))
                        .clipShape(Capsule())
                    Spacer()
                }
                .padding(.leading, 10).padding(.bottom, 52)
            }
            .allowsHitTesting(false)
        }
    }

    private var lookBadge: String {
        if look.logOn { return "LOG (simulasi)" }
        var parts: [String] = []
        if look.styleIndex != 0 { parts.append(look.styleName) }
        if look.presetIndex >= 0 { parts.append(Presets.all[look.presetIndex].name) }
        if let n = look.importedName { parts.append(n + ".cube") }
        return parts.isEmpty ? "GAYA" : parts.joined(separator: " + ")
    }

    private var interactionLayer: some View {
        let tap = SpatialTapGesture().onEnded { v in
            engine.focus(atLayerPoint: v.location, lock: false)
            if panel != .none { panel = .none }
        }
        let hold = LongPressGesture(minimumDuration: 0.6)
            .sequenced(before: DragGesture(minimumDistance: 0))
            .onEnded { v in
                if case .second(true, let d?) = v { engine.focus(atLayerPoint: d.location, lock: true) }
            }
        let pinch = MagnificationGesture()
            .onChanged { s in
                if !pinching { pinching = true; engine.pinchBegan() }
                engine.pinchChanged(scale: s)
            }
            .onEnded { _ in pinching = false }
        let swipe = DragGesture(minimumDistance: 40).onEnded { v in
            guard abs(v.translation.width) > abs(v.translation.height) * 1.5 else { return }
            let all = CamMode.allCases
            guard let i = all.firstIndex(of: engine.mode) else { return }
            let n = v.translation.width < 0 ? i + 1 : i - 1
            if n >= 0 && n < all.count { engine.setMode(all[n]) }
        }
        return Color.clear
            .contentShape(Rectangle())
            .gesture(tap)
            .simultaneousGesture(hold)
            .simultaneousGesture(pinch)
            .simultaneousGesture(swipe)
    }

    private var lensBar: some View {
        HStack(spacing: 8) {
            ForEach(engine.lensOptions) { l in
                let active = isActive(l)
                Button { engine.selectLens(l) } label: {
                    Text(active ? engine.zoomLabel : l.label)
                        .font(.system(size: active ? 14 : 12, weight: .bold))
                        .foregroundColor(active ? .yellow : .white)
                        .frame(width: active ? 40 : 32, height: active ? 40 : 32)
                        .background(Color.black.opacity(0.45))
                        .clipShape(Circle())
                }
            }
        }
        .padding(.bottom, 12)
        .opacity(engine.mode == .pano || engine.isRecording && engine.mode == .timelapse ? 0 : 1)
    }

    private func num(_ s: String) -> Double {
        Double(s.replacingOccurrences(of: "×", with: "")) ?? 1
    }

    private func isActive(_ l: LensOption) -> Bool {
        // lensa aktif = yang labelnya terdekat dengan zoom saat ini
        let cur = num(engine.zoomLabel)
        let best = engine.lensOptions.min(by: { abs(num($0.label) - cur) < abs(num($1.label) - cur) })
        return best?.id == l.id
    }

    @ViewBuilder private var countdownView: some View {
        if let c = engine.countdown {
            Text("\(c)")
                .font(.system(size: 120, weight: .thin))
                .foregroundColor(.yellow)
                .allowsHitTesting(false)
        }
    }

    // MARK: Panorama
    @ViewBuilder private var panoGuide: some View {
        VStack {
            Spacer()
            Rectangle().fill(Color.yellow).frame(height: 1.5).padding(.horizontal, 24)
            Spacer()
        }
        .allowsHitTesting(false)
        VStack {
            Spacer()
            Text(engine.panoActive ? "Geser perlahan, jaga garis tetap lurus" : "Ketuk tombol, lalu geser perlahan \(engine.panoRight ? "ke kanan" : "ke kiri")")
                .font(.system(size: 13, weight: .semibold))
                .padding(.horizontal, 12).padding(.vertical, 6)
                .background(Color.black.opacity(0.55))
                .clipShape(Capsule())
                .padding(.bottom, 64)
        }
        .allowsHitTesting(false)
    }

    @ViewBuilder private var panoStrip: some View {
        if engine.mode == .pano {
            VStack(spacing: 6) {
                if let img = engine.panoPreview, engine.panoActive {
                    Image(uiImage: img)
                        .resizable()
                        .scaledToFit()
                        .frame(height: 54)
                        .clipShape(RoundedRectangle(cornerRadius: 4))
                }
                ProgressView(value: engine.panoProgress)
                    .tint(.yellow)
                    .padding(.horizontal, 40)
                    .opacity(engine.panoActive ? 1 : 0)
            }
            .padding(.top, 10)
            .allowsHitTesting(false)
        }
    }

    // MARK: Bagian bawah
    @ViewBuilder private var bottomArea: some View {
        VStack(spacing: 10) {
            switch panel {
            case .style:
                StylePanel(look: look, close: { panel = .none })
            case .lut:
                LutPanel(look: look, engine: engine, close: { panel = .none })
            case .pro:
                ProPanel(engine: engine, prefs: prefs, close: { panel = .none })
            case .ev:
                EVPanel(engine: engine, close: { panel = .none })
            case .lighting:
                LightingPanel(engine: engine, close: { panel = .none })
            default:
                ModeSelector(engine: engine)
                shutterRow
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.bottom, 26)
        .padding(.top, 8)
    }

    private var shutterRow: some View {
        HStack {
            Button { engine.openPhotos() } label: {
                Group {
                    if let t = engine.thumbnail {
                        Image(uiImage: t).resizable().scaledToFill()
                    } else {
                        Color.gray.opacity(0.3)
                    }
                }
                .frame(width: 52, height: 52)
                .clipShape(RoundedRectangle(cornerRadius: 10))
            }
            Spacer()
            ShutterButton(engine: engine)
            Spacer()
            Button { engine.flipCamera() } label: {
                Image(systemName: "arrow.triangle.2.circlepath.camera")
                    .font(.system(size: 22))
                    .foregroundColor(.white)
                    .frame(width: 52, height: 52)
                    .background(Color.white.opacity(0.16))
                    .clipShape(Circle())
            }
            .disabled(engine.isRecording || engine.panoActive)
        }
        .padding(.horizontal, 28)
    }
}

// MARK: - Bilah atas
struct TopBar: View {
    @ObservedObject var engine: CameraEngine
    @ObservedObject var prefs: Prefs
    @Binding var panel: Panel

    var body: some View {
        HStack(spacing: 8) {
            leftPill
            Spacer()
            centerInfo
            Spacer()
            if engine.mode.isStill {
                iconButton(engine.flash.icon, tint: engine.flash == .off ? .white : .yellow) { engine.flash = engine.flash.next }
                iconButton("livephoto", tint: engine.livePhoto ? .yellow : .white) {
                    engine.livePhoto.toggle()
                    engine.saveState()
                    engine.reconfigure()
                }
            } else if engine.mode == .video || engine.mode == .slomo {
                iconButton(engine.torch ? "flashlight.on.fill" : "flashlight.off.fill", tint: engine.torch ? .yellow : .white) {
                    engine.torch.toggle()
                    engine.applyTorch()
                }
            }
            iconButton("circle.grid.3x3.fill", tint: panel == .menu ? .yellow : .white) {
                panel = (panel == .menu) ? .none : .menu
            }
        }
        .padding(.horizontal, 14)
    }

    @ViewBuilder private var leftPill: some View {
        if engine.mode.isStill {
            Button { prefs.useHEIF.toggle() } label: {
                pillText(prefs.useHEIF ? "HEIF 12" : "JPEG 12")
            }
        } else if engine.mode == .video {
            Button { cycleVideo() } label: {
                pillText(engine.formatInfo.isEmpty ? "\(engine.videoRes.rawValue) \(engine.fps)" : engine.formatInfo)
            }
            .disabled(engine.isRecording)
        } else if engine.mode == .slomo {
            Button {
                engine.slomoFPS = (engine.slomoFPS == 240) ? 120 : 240
                engine.reconfigure()
            } label: { pillText("HD \(engine.slomoFPS)") }
            .disabled(engine.isRecording)
        } else if engine.mode == .timelapse {
            Button { cycleInterval() } label: { pillText("Tiap " + intervalText) }
        } else {
            pillText(engine.panoRight ? "→" : "←")
        }
    }

    private var intervalText: String {
        engine.tlInterval < 1 ? String(format: "%.1fs", engine.tlInterval) : String(format: "%.0fs", engine.tlInterval)
    }

    private func cycleInterval() {
        let opts: [Double] = [0.5, 1, 2, 5, 10]
        let i = opts.firstIndex(of: engine.tlInterval) ?? 1
        engine.tlInterval = opts[(i + 1) % opts.count]
    }

    private func cycleVideo() {
        let combos: [(VideoRes, Int)] = [(.hd, 30), (.hd, 60), (.uhd, 24), (.uhd, 30), (.uhd, 60)]
        let i = combos.firstIndex(where: { $0.0 == engine.videoRes && $0.1 == engine.fps }) ?? 0
        let n = combos[(i + 1) % combos.count]
        engine.videoRes = n.0
        engine.fps = n.1
        engine.reconfigure()
    }

    @ViewBuilder private var centerInfo: some View {
        if engine.isRecording {
            HStack(spacing: 6) {
                Circle().fill(Color.red).frame(width: 9, height: 9)
                Text(timeString(engine.recordSeconds))
                    .font(.system(size: 16, weight: .semibold, design: .monospaced))
            }
        } else if engine.mode.isStill {
            HStack(spacing: 8) {
                if engine.ev != 0 {
                    Text(String(format: "EV %+.1f", engine.ev))
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundColor(.yellow)
                }
                if engine.night { Image(systemName: "moon.fill").foregroundColor(.yellow).font(.system(size: 13)) }
                if engine.timer > 0 { Text("⏱\(engine.timer)s").font(.system(size: 13, weight: .semibold)).foregroundColor(.yellow) }
            }
        }
    }

    private func timeString(_ s: Double) -> String {
        let t = Int(s)
        return String(format: "%02d:%02d", t / 60, t % 60)
    }

    private func pillText(_ s: String) -> some View {
        Text(s)
            .font(.system(size: 13, weight: .bold))
            .foregroundColor(.white)
            .padding(.horizontal, 10).padding(.vertical, 6)
            .background(Color.white.opacity(0.16))
            .clipShape(Capsule())
    }

    private func iconButton(_ name: String, tint: Color, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: name)
                .font(.system(size: 16, weight: .semibold))
                .foregroundColor(tint)
                .frame(width: 36, height: 36)
                .background(Color.white.opacity(0.16))
                .clipShape(Circle())
        }
    }
}

// MARK: - Menu kisi
struct MenuItem: Identifiable {
    let id = UUID()
    let icon: String
    let title: String
    let active: Bool
    let action: () -> Void
}

struct MenuGrid: View {
    @ObservedObject var engine: CameraEngine
    @ObservedObject var look: LookState
    @ObservedObject var prefs: Prefs
    @Binding var panel: Panel
    @Binding var showSettings: Bool

    private var items: [MenuItem] {
        var a: [MenuItem] = []
        switch engine.mode {
        case .photo, .portrait:
            a.append(MenuItem(icon: engine.flash.icon, title: "FLASH " + engine.flash.label, active: engine.flash != .off) { engine.flash = engine.flash.next })
            a.append(MenuItem(icon: "livephoto", title: "LIVE", active: engine.livePhoto) {
                engine.livePhoto.toggle(); engine.saveState(); engine.reconfigure()
            })
            a.append(MenuItem(icon: "moon.fill", title: "MALAM", active: engine.night) {
                engine.night.toggle(); engine.saveState(); engine.applyNight()
            })
            a.append(MenuItem(icon: "timer", title: engine.timer == 0 ? "TIMER" : "TIMER \(engine.timer)s", active: engine.timer > 0) {
                let o = [0, 3, 5, 10]
                engine.timer = o[((o.firstIndex(of: engine.timer) ?? 0) + 1) % o.count]
            })
            a.append(MenuItem(icon: "plusminus", title: "EKSPOSUR", active: engine.ev != 0) { panel = .ev })
            a.append(MenuItem(icon: "paintpalette.fill", title: "GAYA", active: look.styleIndex != 0) { panel = .style })
            a.append(MenuItem(icon: "film", title: "LUT", active: look.presetIndex >= 0 || look.importedName != nil) { panel = .lut })
            a.append(MenuItem(icon: "aspectratio", title: "ASPEK " + engine.aspect.rawValue, active: engine.aspect != .r43) {
                engine.aspect = engine.aspect.next; engine.saveState()
            })
            if engine.mode == .portrait {
                a.append(MenuItem(icon: "light.max", title: "PENCAHAYAAN", active: true) { panel = .lighting })
            }
            a.append(MenuItem(icon: "slider.horizontal.3", title: "PRO", active: false) { panel = .pro })
        case .video:
            a.append(MenuItem(icon: "sparkles.tv", title: "DOLBY VISION", active: engine.dolby && engine.dolbySupported) {
                engine.setDolby(!engine.dolby)
            })
            a.append(MenuItem(icon: "film", title: "LUT / PRESET", active: look.presetIndex >= 0 || look.importedName != nil) { panel = .lut })
            a.append(MenuItem(icon: "paintpalette.fill", title: "GAYA", active: look.styleIndex != 0) { panel = .style })
            a.append(MenuItem(icon: "waveform.path", title: "LOG", active: look.logOn) {
                look.logOn.toggle()
            })
            a.append(MenuItem(icon: "video.badge.waveform", title: "STABIL", active: engine.stabilize) {
                engine.stabilize.toggle(); engine.reconfigure()
            })
            a.append(MenuItem(icon: "plusminus", title: "EKSPOSUR", active: engine.ev != 0) { panel = .ev })
            a.append(MenuItem(icon: "slider.horizontal.3", title: "PRO", active: false) { panel = .pro })
        case .slomo:
            a.append(MenuItem(icon: "plusminus", title: "EKSPOSUR", active: engine.ev != 0) { panel = .ev })
            a.append(MenuItem(icon: "slider.horizontal.3", title: "PRO", active: false) { panel = .pro })
        case .timelapse:
            a.append(MenuItem(icon: "paintpalette.fill", title: "GAYA", active: look.styleIndex != 0) { panel = .style })
            a.append(MenuItem(icon: "film", title: "LUT", active: look.presetIndex >= 0 || look.importedName != nil) { panel = .lut })
            a.append(MenuItem(icon: "plusminus", title: "EKSPOSUR", active: engine.ev != 0) { panel = .ev })
            a.append(MenuItem(icon: "slider.horizontal.3", title: "PRO", active: false) { panel = .pro })
        case .pano:
            a.append(MenuItem(icon: engine.panoRight ? "arrow.right" : "arrow.left", title: engine.panoRight ? "ARAH: KANAN" : "ARAH: KIRI", active: true) {
                if !engine.panoActive { engine.panoRight.toggle() }
            })
        }
        a.append(MenuItem(icon: "gearshape.fill", title: "SETELAN", active: false) { panel = .none; showSettings = true })
        return a
    }

    var body: some View {
        let cols = [GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible())]
        LazyVGrid(columns: cols, spacing: 10) {
            ForEach(items) { it in
                Button(action: it.action) {
                    VStack(spacing: 6) {
                        Image(systemName: it.icon)
                            .font(.system(size: 22))
                            .foregroundColor(it.active ? .yellow : .white)
                            .frame(height: 26)
                        Text(it.title)
                            .font(.system(size: 10, weight: .bold))
                            .foregroundColor(.white.opacity(0.9))
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)
                    }
                    .frame(maxWidth: .infinity)
                    .frame(height: 70)
                    .background(Color.white.opacity(0.14))
                    .clipShape(RoundedRectangle(cornerRadius: 18))
                }
            }
        }
        .padding(12)
        .background(.ultraThinMaterial)
        .clipShape(RoundedRectangle(cornerRadius: 28))
    }
}

// MARK: - Pemilih mode
struct ModeSelector: View {
    @ObservedObject var engine: CameraEngine
    var body: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 22) {
                    ForEach(CamMode.allCases) { m in
                        Button { engine.setMode(m) } label: {
                            Text(m.rawValue)
                                .font(.system(size: 13, weight: .bold))
                                .foregroundColor(engine.mode == m ? .yellow : .white.opacity(0.85))
                        }
                        .id(m)
                        .disabled(engine.isRecording || engine.panoActive)
                    }
                }
                .padding(.horizontal, 140)
            }
            .frame(height: 24)
            .onChange(of: engine.mode) {
                withAnimation { proxy.scrollTo(engine.mode, anchor: .center) }
            }
            .onAppear { proxy.scrollTo(engine.mode, anchor: .center) }
        }
    }
}

struct ShutterButton: View {
    @ObservedObject var engine: CameraEngine
    var body: some View {
        Button { engine.shutterPressed() } label: {
            ZStack {
                Circle().stroke(Color.white, lineWidth: 4).frame(width: 78, height: 78)
                if engine.mode.isStill {
                    Circle().fill(Color.white).frame(width: 64, height: 64)
                } else if engine.mode == .pano {
                    if engine.panoActive {
                        RoundedRectangle(cornerRadius: 6).fill(Color.red).frame(width: 30, height: 30)
                    } else {
                        Circle().fill(Color.white).frame(width: 64, height: 64)
                    }
                } else {
                    if engine.isRecording {
                        RoundedRectangle(cornerRadius: 6).fill(Color.red).frame(width: 30, height: 30)
                    } else {
                        Circle().fill(Color.red).frame(width: 64, height: 64)
                    }
                }
            }
        }
    }
}
