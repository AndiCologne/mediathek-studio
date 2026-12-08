import SwiftUI
import AppKit

/// Ersatz-Poster, wenn kein Kinoposter verfügbar ist:
/// Vorschaubild der Sendung (falls vorhanden) oder Farbverlauf, darüber Titel und Unterzeile.
struct PosterView: View {
    let titel: String
    let unterzeile: String
    var hintergrund: NSImage? = nil

    var body: some View {
        // Der Farbverlauf bestimmt die Größe, alles andere liegt darüber.
        LinearGradient(colors: Self.farben(fuer: titel), startPoint: .topLeading, endPoint: .bottomTrailing)
            .overlay {
                if let hintergrund {
                    Image(nsImage: hintergrund)
                        .resizable()
                        .scaledToFill()
                }
            }
            .overlay {
                LinearGradient(colors: [.black.opacity(0.05), .black.opacity(0.25), .black.opacity(0.9)],
                               startPoint: .top, endPoint: .bottom)
            }
            .overlay(alignment: .bottomLeading) {
                GeometryReader { geo in
                    let b = geo.size.width
                    VStack(alignment: .leading, spacing: b * 0.025) {
                        Spacer(minLength: 0)
                        Text(titel)
                            .font(.system(size: b * 0.12, weight: .heavy, design: .serif))
                            .lineLimit(3)
                            .minimumScaleFactor(0.5)
                        if !unterzeile.isEmpty {
                            Text(unterzeile.uppercased())
                                .font(.system(size: max(7, b * 0.045), weight: .semibold))
                                .tracking(b * 0.006)
                                .opacity(0.85)
                                .lineLimit(1)
                        }
                    }
                    .foregroundStyle(.white)
                    .shadow(color: .black.opacity(0.6), radius: b * 0.02)
                    .padding(b * 0.07)
                    .frame(width: b, height: geo.size.height, alignment: .bottomLeading)
                }
            }
            .clipped()
    }

    /// Gleicher Titel ergibt immer dieselben Farben.
    static func farben(fuer text: String) -> [Color] {
        var h: UInt64 = 5381
        for b in text.utf8 { h = (h &* 33) &+ UInt64(b) }
        let ton = Double(h % 360) / 360
        return [
            Color(hue: ton, saturation: 0.55, brightness: 0.6),
            Color(hue: (ton + 0.12).truncatingRemainder(dividingBy: 1), saturation: 0.7, brightness: 0.22)
        ]
    }
}

/// Bewertungs-Abzeichen im Stil des IMDb-Logos (gelbes Feld, schwarze Schrift).
struct ImdbLogo: View {
    var hoehe: CGFloat = 18

    var body: some View {
        Text("IMDb")
            .font(.system(size: hoehe * 0.72, weight: .black))
            .tracking(-hoehe * 0.02)
            .foregroundStyle(.black)
            .padding(.horizontal, hoehe * 0.28)
            .frame(height: hoehe)
            .background(Color(red: 0.96, green: 0.77, blue: 0.09), in: RoundedRectangle(cornerRadius: hoehe * 0.2))
    }
}
