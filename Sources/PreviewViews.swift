import SwiftUI
import AVFoundation
import UIKit

final class PreviewUIView: UIView {
    let previewLayer = AVCaptureVideoPreviewLayer()
    let displayLayer = AVSampleBufferDisplayLayer()

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .black
        previewLayer.videoGravity = .resizeAspect
        displayLayer.videoGravity = .resizeAspect
        layer.addSublayer(previewLayer)
        layer.addSublayer(displayLayer)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) belum diimplementasikan") }

    override func layoutSubviews() {
        super.layoutSubviews()
        previewLayer.frame = bounds
        displayLayer.frame = bounds
        if let c = previewLayer.connection, c.isVideoOrientationSupported {
            c.videoOrientation = .portrait
        }
    }
}

struct CameraPreview: UIViewRepresentable {
    @ObservedObject var engine: CameraEngine

    func makeUIView(context: Context) -> PreviewUIView {
        let v = PreviewUIView()
        v.previewLayer.session = engine.session
        engine.previewLayer = v.previewLayer
        engine.displayLayer = v.displayLayer
        return v
    }

    func updateUIView(_ v: PreviewUIView, context: Context) {
        v.displayLayer.isHidden = !engine.useGradedPreview
        if let c = v.previewLayer.connection, c.isVideoOrientationSupported {
            c.videoOrientation = .portrait
        }
    }
}

struct GridLines: View {
    var body: some View {
        GeometryReader { g in
            Path { p in
                for i in 1...2 {
                    let x = g.size.width * CGFloat(i) / 3
                    p.move(to: CGPoint(x: x, y: 0))
                    p.addLine(to: CGPoint(x: x, y: g.size.height))
                    let y = g.size.height * CGFloat(i) / 3
                    p.move(to: CGPoint(x: 0, y: y))
                    p.addLine(to: CGPoint(x: g.size.width, y: y))
                }
            }
            .stroke(Color.white.opacity(0.28), lineWidth: 0.6)
        }
        .allowsHitTesting(false)
    }
}

struct LevelLine: View {
    let roll: Double
    var body: some View {
        GeometryReader { g in
            let level = abs(roll) < 1.0
            Rectangle()
                .fill(level ? Color.yellow : Color.white.opacity(0.75))
                .frame(width: g.size.width * (level ? 0.28 : 0.2), height: 1.5)
                .rotationEffect(.degrees(-roll))
                .position(x: g.size.width / 2, y: g.size.height / 2)
                .opacity(abs(roll) < 15 ? 1 : 0)
        }
        .allowsHitTesting(false)
    }
}

struct AspectMask: View {
    let aspect: AspectOpt
    var body: some View {
        GeometryReader { g in
            let w = g.size.width
            let h = g.size.height
            let bar: CGFloat = {
                switch aspect {
                case .r43: return 0
                case .r11: return max(0, (h - w) / 2)
                case .r169: return max(0, (w - h * 0.5625) / 2)
                }
            }()
            if aspect == .r11 {
                VStack(spacing: 0) {
                    Color.black.opacity(0.75).frame(height: bar)
                    Spacer()
                    Color.black.opacity(0.75).frame(height: bar)
                }
            } else if aspect == .r169 {
                HStack(spacing: 0) {
                    Color.black.opacity(0.75).frame(width: bar)
                    Spacer()
                    Color.black.opacity(0.75).frame(width: bar)
                }
            }
        }
        .allowsHitTesting(false)
    }
}

struct HistogramView: View {
    let bins: [Float]
    var body: some View {
        GeometryReader { g in
            HStack(alignment: .bottom, spacing: 0.5) {
                ForEach(0..<bins.count, id: \.self) { i in
                    Rectangle()
                        .fill(Color.white.opacity(0.85))
                        .frame(height: max(1, CGFloat(bins[i]) * g.size.height))
                }
            }
            .frame(maxHeight: .infinity, alignment: .bottom)
        }
        .frame(width: 96, height: 44)
        .padding(4)
        .background(Color.black.opacity(0.4))
        .clipShape(RoundedRectangle(cornerRadius: 6))
        .allowsHitTesting(false)
    }
}
