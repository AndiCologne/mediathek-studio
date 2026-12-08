import SwiftUI
import AppKit

/// Das App-Symbol, gezeichnet in SwiftUI (Raster 1024 × 1024 wie bei macOS-Symbolen).
struct AppIconView: View {
    var groesse: CGFloat = 1024

    private var s: CGFloat { groesse / 1024 }

    static let nacht1 = Color(red: 0.11, green: 0.13, blue: 0.36)
    static let nacht2 = Color(red: 0.36, green: 0.16, blue: 0.55)
    static let glut1 = Color(red: 1.00, green: 0.58, blue: 0.28)
    static let glut2 = Color(red: 0.98, green: 0.22, blue: 0.47)

    var body: some View {
        ZStack {
            // Grundfläche
            RoundedRectangle(cornerRadius: 185 * s, style: .continuous)
                .fill(LinearGradient(colors: [Self.nacht2, Self.nacht1],
                                     startPoint: .topLeading, endPoint: .bottomTrailing))
                .overlay(
                    RoundedRectangle(cornerRadius: 185 * s, style: .continuous)
                        .fill(RadialGradient(colors: [.white.opacity(0.18), .clear],
                                             center: .topLeading, startRadius: 0, endRadius: 700 * s))
                )
                .frame(width: 824 * s, height: 824 * s)
                .shadow(color: .black.opacity(0.35), radius: 14 * s, y: 10 * s)

            // Bildschirm
            ZStack {
                RoundedRectangle(cornerRadius: 56 * s, style: .continuous)
                    .fill(.white)
                    .frame(width: 560 * s, height: 380 * s)
                RoundedRectangle(cornerRadius: 34 * s, style: .continuous)
                    .fill(LinearGradient(colors: [Self.glut1, Self.glut2],
                                         startPoint: .topLeading, endPoint: .bottomTrailing))
                    .frame(width: 504 * s, height: 324 * s)
                Abspielen()
                    .fill(.white)
                    .frame(width: 120 * s, height: 136 * s)
                    .offset(x: 12 * s)
                    .shadow(color: .black.opacity(0.15), radius: 6 * s, y: 3 * s)
            }
            .offset(y: -70 * s)

            // Fuß des Bildschirms
            Capsule()
                .fill(.white.opacity(0.9))
                .frame(width: 220 * s, height: 26 * s)
                .offset(y: 160 * s)

            // Download-Plakette
            ZStack {
                Circle()
                    .fill(.white)
                    .frame(width: 250 * s, height: 250 * s)
                    .shadow(color: .black.opacity(0.3), radius: 12 * s, y: 6 * s)
                Pfeil()
                    .fill(LinearGradient(colors: [Self.nacht2, Self.nacht1],
                                         startPoint: .top, endPoint: .bottom))
                    .frame(width: 120 * s, height: 140 * s)
            }
            .offset(x: 230 * s, y: 215 * s)
        }
        .frame(width: groesse, height: groesse)
    }

    /// Abgerundetes Abspiel-Dreieck.
    private struct Abspielen: Shape {
        func path(in r: CGRect) -> Path {
            var p = Path()
            p.move(to: CGPoint(x: r.minX, y: r.minY))
            p.addLine(to: CGPoint(x: r.maxX, y: r.midY))
            p.addLine(to: CGPoint(x: r.minX, y: r.maxY))
            p.closeSubpath()
            return p.strokedPath(StrokeStyle(lineWidth: r.width * 0.12, lineJoin: .round)).union(p)
        }
    }

    /// Pfeil nach unten mit Ablage.
    private struct Pfeil: Shape {
        func path(in r: CGRect) -> Path {
            let w = r.width, h = r.height
            var p = Path()
            // Schaft
            p.addRoundedRect(in: CGRect(x: r.midX - w * 0.13, y: r.minY, width: w * 0.26, height: h * 0.5),
                             cornerSize: CGSize(width: w * 0.06, height: w * 0.06))
            // Spitze
            var spitze = Path()
            spitze.move(to: CGPoint(x: r.minX + w * 0.08, y: r.minY + h * 0.38))
            spitze.addLine(to: CGPoint(x: r.maxX - w * 0.08, y: r.minY + h * 0.38))
            spitze.addLine(to: CGPoint(x: r.midX, y: r.minY + h * 0.78))
            spitze.closeSubpath()
            p.addPath(spitze.strokedPath(StrokeStyle(lineWidth: w * 0.08, lineJoin: .round)).union(spitze))
            // Ablage
            p.addRoundedRect(in: CGRect(x: r.minX, y: r.maxY - h * 0.12, width: w, height: h * 0.12),
                             cornerSize: CGSize(width: h * 0.06, height: h * 0.06))
            return p
        }
    }

    // MARK: Ausgabe

    @MainActor
    static func bild(pixel: CGFloat) -> NSImage? {
        let r = ImageRenderer(content: AppIconView(groesse: pixel))
        r.scale = 1
        return r.nsImage
    }

    /// Schreibt ein .iconset für iconutil.
    @MainActor
    static func iconsetSchreiben(nach ordner: URL) throws {
        try FileManager.default.createDirectory(at: ordner, withIntermediateDirectories: true)
        for basis in [16, 32, 128, 256, 512] {
            for faktor in [1, 2] {
                let px = CGFloat(basis * faktor)
                let name = faktor == 1 ? "icon_\(basis)x\(basis).png" : "icon_\(basis)x\(basis)@2x.png"
                guard let bild = bild(pixel: px), let cg = bild.cgImage(forProposedRect: nil, context: nil, hints: nil) else { continue }
                let rep = NSBitmapImageRep(cgImage: cg)
                try rep.representation(using: .png, properties: [:])?.write(to: ordner.appendingPathComponent(name))
            }
        }
    }
}
