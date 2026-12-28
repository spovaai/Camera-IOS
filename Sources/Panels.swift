import SwiftUI
import UniformTypeIdentifiers

// MARK: - Komponen kecil
struct PanelHeader: View {
    let title: String
    var trailing: (String, () -> Void)? = nil
    let close: () -> Void
    var body: some View {
        HStack {
            Text(title).font(.system(size: 13, weight: .bold)).foregroundColor(.white)
            Spacer()
            if let t = trailing {
                Button(t.0, action: t.1)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(.yellow)
                    .padding(.trailing, 8)
            }
            Button(action: close) {
                Image(systemName: "xmark")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundColor(.white)
                    .frame(width: 28, height: 28)
                    .background(Color.white.opacity(0.2))
                    .clipShape(Circle())
            }
        }
        .padding(.horizontal, 18)
    }
}

struct LabeledSlider: View {
    let label: String
    let valueText: String
    @Binding var value: Double
    let range: ClosedRange<Double>
    var onEdit: (() -> Void)? = nil
    var body: some View {
        VStack(spacing: 2) {
            HStack {
                Text(label).font(.system(size: 11, weight: .bold)).foregroundColor(.white.opacity(0.8))
                Spacer()
                Text(valueText).font(.system(size: 11, weight: .semibold, design: .monospaced)).foregroundColor(.yellow)
            }
            Slider(value: Binding(get: { value }, set: { value = $0; onEdit?() }), in: range)
                .tint(.yellow)
        }
        .padding(.horizontal, 18)
    }
}

// MARK: - Panel Gaya (carousel + pad TONA/WARNA + PALET)
struct StylePanel: View {
    @ObservedObject var look: LookState
    let close: () -> Void

    var body: some View {
        VStack(spacing: 10) {
            PanelHeader(title: "GAYA FOTOGRAFI", trailing: ("Reset", { look.styleIndex = 0; look.resetAdjust() }), close: close)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    ForEach(Array(Styles.all.enumerated()), id: \.offset) { i, s in
                        Button { look.styleIndex = i } label: {
                            Text(s.name)
                                .font(.system(size: 12, weight: .bold))
                                .foregroundColor(look.styleIndex == i ? .black : .white)
                                .padding(.horizontal, 14).padding(.vertical, 9)
                                .background(look.styleIndex == i ? Color.yellow : Color.white.opacity(0.16))
                                .clipShape(Capsule())
                        }
                    }
                }
                .padding(.horizontal, 18)
            }
            HStack(alignment: .center, spacing: 14) {
                TonePad(tone: $look.tone, color: $look.color)
                    .frame(width: 150, height: 150)
                VStack(alignment: .leading, spacing: 8) {
                    Text("PALET").font(.system(size: 11, weight: .bold)).foregroundColor(.white.opacity(0.8))
                    Slider(value: $look.palette, in: 0...100).tint(.yellow)
                    Text("Intensitas gaya \(Int(look.palette))%")
                        .font(.system(size: 11)).foregroundColor(.white.opacity(0.7))
                    Text("Gaya ikut tersimpan di hasil foto & video.")
                        .font(.system(size: 10)).foregroundColor(.white.opacity(0.55))
                }
            }
            .padding(.horizontal, 18)
        }
        .padding(.vertical, 10)
        .background(Color.black.opacity(0.0))
    }
}

/// Pad dua sumbu: horizontal = WARNA, vertikal = TONA (atas = lebih terang).
struct TonePad: View {
    @Binding var tone: Double
    @Binding var color: Double

    var body: some View {
        GeometryReader { g in
            let w = g.size.width, h = g.size.height
            let x = (color + 100) / 200 * w
            let y = (1 - (tone + 100) / 200) * h
            ZStack {
                RoundedRectangle(cornerRadius: 14)
                    .fill(LinearGradient(colors: [Color.white.opacity(0.28), Color.black.opacity(0.45)], startPoint: .top, endPoint: .bottom))
                RoundedRectangle(cornerRadius: 14)
                    .fill(LinearGradient(colors: [Color.gray.opacity(0.0), Color.orange.opacity(0.35)], startPoint: .leading, endPoint: .trailing))
                Path { p in
                    p.move(to: CGPoint(x: w / 2, y: 0)); p.addLine(to: CGPoint(x: w / 2, y: h))
                    p.move(to: CGPoint(x: 0, y: h / 2)); p.addLine(to: CGPoint(x: w, y: h / 2))
                }
                .stroke(Color.white.opacity(0.25), lineWidth: 1)
                Text("TONA").font(.system(size: 9, weight: .bold)).foregroundColor(.white.opacity(0.7))
                    .position(x: 22, y: 12)
                Text("WARNA").font(.system(size: 9, weight: .bold)).foregroundColor(.white.opacity(0.7))
                    .position(x: w - 24, y: h - 12)
                Circle().fill(Color.white).frame(width: 26, height: 26)
                    .shadow(radius: 3)
                    .position(x: x, y: y)
            }
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0).onChanged { v in
                let cx = max(0, min(w, v.location.x))
                let cy = max(0, min(h, v.location.y))
                color = (cx / w * 200 - 100).rounded()
                tone = ((1 - cy / h) * 200 - 100).rounded()
            })
            .onTapGesture(count: 2) { tone = 0; color = 0 }
        }
    }
}

// MARK: - Panel LUT / Preset
struct LutPanel: View {
    @ObservedObject var look: LookState
    @ObservedObject var engine: CameraEngine
    let close: () -> Void
    @State private var importing = false

    var body: some View {
        VStack(spacing: 10) {
            PanelHeader(title: "PRESET / LUT", trailing: ("Matikan", { look.presetIndex = -1; look.clearImported() }), close: close)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    chip("ASLI", selected: look.presetIndex < 0) { look.presetIndex = -1 }
                    ForEach(Array(Presets.all.enumerated()), id: \.offset) { i, p in
                        chip(p.name, selected: look.presetIndex == i) { look.presetIndex = i }
                    }
                }
                .padding(.horizontal, 18)
            }
            HStack(spacing: 10) {
                Button { importing = true } label: {
                    Label(look.importedName.map { $0 + ".cube" } ?? "Impor file .cube", systemImage: "square.and.arrow.down")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundColor(.white)
                        .padding(.horizontal, 12).padding(.vertical, 8)
                        .background(Color.white.opacity(0.16))
                        .clipShape(Capsule())
                }
                if look.importedName != nil {
                    Button { look.clearImported() } label: {
                        Image(systemName: "trash").foregroundColor(.red)
                    }
                }
                Spacer()
                Toggle(isOn: $look.logOn) {
                    Text("LOG").font(.system(size: 12, weight: .bold)).foregroundColor(.white)
                }
                .toggleStyle(.switch)
                .fixedSize()
                .tint(.yellow)
            }
            .padding(.horizontal, 18)
            if engine.mode == .video && engine.dolby && engine.dolbySupported && look.isActive {
                Text("Dolby Vision akan dimatikan otomatis saat LUT/LOG aktif (keduanya tidak bisa bersamaan).")
                    .font(.system(size: 10)).foregroundColor(.orange)
                    .padding(.horizontal, 18)
            }
        }
        .padding(.vertical, 10)
        .fileImporter(isPresented: $importing, allowedContentTypes: [UTType(filenameExtension: "cube") ?? .data, .plainText, .data]) { r in
            if case .success(let url) = r {
                let ok = look.importCube(url: url)
                engine.say(ok ? "LUT dimuat" : "File .cube tidak valid")
            }
        }
    }

    private func chip(_ t: String, selected: Bool, _ a: @escaping () -> Void) -> some View {
        Button(action: a) {
            Text(t)
                .font(.system(size: 12, weight: .bold))
                .foregroundColor(selected ? .black : .white)
                .padding(.horizontal, 14).padding(.vertical, 9)
                .background(selected ? Color.yellow : Color.white.opacity(0.16))
                .clipShape(Capsule())
        }
    }
}

// MARK: - Panel EV
struct EVPanel: View {
    @ObservedObject var engine: CameraEngine
    let close: () -> Void
    var body: some View {
        VStack(spacing: 8) {
            PanelHeader(title: "EKSPOSUR", trailing: ("Reset", { engine.setEV(0) }), close: close)
            LabeledSlider(label: "EV", valueText: String(format: "%+.1f", engine.ev),
                          value: Binding(get: { Double(engine.ev) }, set: { engine.setEV(Float($0)) }),
                          range: -3...3)
        }
        .padding(.vertical, 10)
    }
}

// MARK: - Panel Pencahayaan Potret
struct LightingPanel: View {
    @ObservedObject var engine: CameraEngine
    let close: () -> Void
    var body: some View {
        VStack(spacing: 10) {
            PanelHeader(title: "PENCAHAYAAN POTRET", close: close)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    ForEach(LightingFX.allCases) { l in
                        Button { engine.lighting = l } label: {
                            Text(l.rawValue)
                                .font(.system(size: 12, weight: .bold))
                                .foregroundColor(engine.lighting == l ? .black : .white)
                                .padding(.horizontal, 14).padding(.vertical, 9)
                                .background(engine.lighting == l ? Color.yellow : Color.white.opacity(0.16))
                                .clipShape(Capsule())
                        }
                    }
                }
                .padding(.horizontal, 18)
            }
            LabeledSlider(label: "KEDALAMAN (ƒ)", valueText: String(format: "ƒ%.1f", engine.aperture),
                          value: Binding(get: { Double(engine.aperture) }, set: { engine.aperture = Float($0) }),
                          range: 1.4...16)
            Text("Efek potret bekerja untuk orang (bukan benda) dan diterapkan saat foto diambil.")
                .font(.system(size: 10)).foregroundColor(.white.opacity(0.55))
                .padding(.horizontal, 18)
        }
        .padding(.vertical, 10)
    }
}

// MARK: - Panel Pro (manual)
struct ProPanel: View {
    @ObservedObject var engine: CameraEngine
    @ObservedObject var prefs: Prefs
    let close: () -> Void

    var body: some View {
        VStack(spacing: 6) {
            PanelHeader(title: "PRO", close: close)
            ScrollView {
                VStack(spacing: 10) {
                    Toggle(isOn: Binding(get: { engine.manualExposure }, set: { engine.manualExposure = $0; engine.applyManualExposure() })) {
                        Text("ISO / Rana manual").font(.system(size: 12, weight: .bold)).foregroundColor(.white)
                    }.tint(.yellow).padding(.horizontal, 18)
                    if engine.manualExposure {
                        LabeledSlider(label: "ISO", valueText: "\(Int(engine.isoValue))",
                                      value: Binding(get: { Double(engine.isoValue) }, set: { engine.isoValue = Float($0) }),
                                      range: Double(engine.isoMin)...Double(max(engine.isoMax, engine.isoMin + 1)),
                                      onEdit: { engine.applyManualExposure() })
                        LabeledSlider(label: "RANA", valueText: engine.shutterLabel(),
                                      value: Binding(get: { engine.shutterT }, set: { engine.shutterT = $0 }),
                                      range: 0...1, onEdit: { engine.applyManualExposure() })
                    }
                    Toggle(isOn: Binding(get: { engine.manualFocus }, set: { engine.manualFocus = $0; engine.applyManualFocus() })) {
                        Text("Fokus manual").font(.system(size: 12, weight: .bold)).foregroundColor(.white)
                    }.tint(.yellow).padding(.horizontal, 18)
                    if engine.manualFocus {
                        LabeledSlider(label: "FOKUS", valueText: String(format: "%.2f", engine.lensPos),
                                      value: Binding(get: { Double(engine.lensPos) }, set: { engine.lensPos = Float($0) }),
                                      range: 0...1, onEdit: { engine.applyManualFocus() })
                    }
                    Toggle(isOn: Binding(get: { engine.manualWB }, set: { engine.manualWB = $0; engine.applyManualWB() })) {
                        Text("White balance manual").font(.system(size: 12, weight: .bold)).foregroundColor(.white)
                    }.tint(.yellow).padding(.horizontal, 18)
                    if engine.manualWB {
                        LabeledSlider(label: "SUHU WARNA", valueText: "\(Int(engine.wbKelvin))K",
                                      value: Binding(get: { Double(engine.wbKelvin) }, set: { engine.wbKelvin = Float($0) }),
                                      range: 2500...9000, onEdit: { engine.applyManualWB() })
                    }
                    Divider().background(Color.white.opacity(0.2)).padding(.horizontal, 18)
                    Toggle(isOn: $prefs.showHistogram) { Text("Histogram").font(.system(size: 12, weight: .bold)).foregroundColor(.white) }
                        .tint(.yellow).padding(.horizontal, 18)
                    Toggle(isOn: $prefs.showZebra) { Text("Zebra (area overekspos)").font(.system(size: 12, weight: .bold)).foregroundColor(.white) }
                        .tint(.yellow).padding(.horizontal, 18)
                    Toggle(isOn: $prefs.showPeaking) { Text("Focus peaking").font(.system(size: 12, weight: .bold)).foregroundColor(.white) }
                        .tint(.yellow).padding(.horizontal, 18)
                    Text("Zebra, peaking, dan histogram hanya tampil di layar, tidak ikut tersimpan.")
                        .font(.system(size: 10)).foregroundColor(.white.opacity(0.55))
                        .padding(.horizontal, 18)
                }
            }
            .frame(maxHeight: 230)
        }
        .padding(.vertical, 10)
    }
}

// MARK: - Setelan
struct SettingsView: View {
    @ObservedObject var prefs: Prefs
    @ObservedObject var engine: CameraEngine
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                Section("Kamera") {
                    Toggle("Kisi (grid)", isOn: $prefs.showGrid)
                    Toggle("Level horizon", isOn: $prefs.showLevel)
                    Toggle("Cerminkan kamera depan", isOn: $prefs.mirrorFront)
                        .onChange(of: prefs.mirrorFront) { engine.reconfigure() }
                    Toggle("Utamakan pemotretan lebih cepat", isOn: $prefs.fastShooting)
                    Toggle("Pertahankan setelan", isOn: $prefs.preserve)
                    Toggle("Format HEIF (mati = JPEG)", isOn: $prefs.useHEIF)
                }
                Section("Tampilan layar") {
                    Toggle("Histogram", isOn: $prefs.showHistogram)
                    Toggle("Zebra", isOn: $prefs.showZebra)
                    Toggle("Focus peaking", isOn: $prefs.showPeaking)
                }
                Section("Catatan") {
                    Text("Gaya, preset/LUT, dan LOG disimpan ke hasil foto dan video. Live Photo otomatis nonaktif saat Gaya, Potret, atau rasio selain 4:3 dipakai.")
                        .font(.footnote)
                    Text("Dolby Vision tidak bisa bersamaan dengan LUT/LOG.")
                        .font(.footnote)
                }
            }
            .navigationTitle("Setelan Kamera")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Selesai") { dismiss() } } }
        }
    }
}
