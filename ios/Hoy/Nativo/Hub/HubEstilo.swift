import SwiftUI
import UIKit

/// Medidas, colores y letras del hub del rediseño (docs/rediseno.md): blanco y negro con el musgo solo en lo vivo,
/// cifras y títulos en Big Shoulders Display, texto en Work Sans. Espaciado medio, esquinas suaves.
/// No sigue el tema de Apariencia a propósito: el hub tiene su propio aspecto, en claro y en oscuro.
enum Hub {
    static let columnas = 8
    static let fila: CGFloat = 40          // alto de una fila de la rejilla
    static let hueco: CGFloat = 10         // entre widgets
    static let relleno: CGFloat = 14       // dentro de cada widget
    static let margen: CGFloat = 22        // a los lados de la pantalla
    static let radioWidget: CGFloat = 16
    static let radioEscena: CGFloat = 26

    private static func ui(_ h: UInt32) -> UIColor {
        UIColor(red: CGFloat((h >> 16) & 0xff) / 255, green: CGFloat((h >> 8) & 0xff) / 255, blue: CGFloat(h & 0xff) / 255, alpha: 1)
    }
    private static func dinamico(_ claro: UInt32, _ oscuro: UInt32) -> Color {
        Color(uiColor: UIColor { rasgos in rasgos.userInterfaceStyle == .dark ? Hub.ui(oscuro) : Hub.ui(claro) })
    }
    static let pantalla = dinamico(0xFFFFFF, 0x0E0E0E)
    static let widget = dinamico(0xF6F6F4, 0x161615)
    static let texto = dinamico(0x0B0B0B, 0xF2F2EF)
    static let suave = dinamico(0x6F6F6B, 0x8E8E89)
    static let linea = dinamico(0xE6E6E2, 0x222220)
    static let musgo = dinamico(0x5F7F35, 0x93B65E)
    static let aviso = dinamico(0xB4432F, 0xE07A62)

    /// El color de un widget a tu manera (sin elegir, el musgo de siempre).
    static func acento(_ nombre: String?) -> Color {
        switch nombre {
        case "tinta": return texto
        case "teja": return dinamico(0xC8734A, 0xE0895E)
        case "cielo": return dinamico(0x3B6E9C, 0x7EB0DB)
        case "ocre": return dinamico(0xB7862F, 0xE2B45A)
        default: return musgo
        }
    }

    /// Las cifras grandes (y el saludo): Big Shoulders Display gruesa; sin ella, la del sistema estrecha y gruesa.
    static func letraCifra(_ tam: CGFloat) -> Font {
        Letras.lista("Big Shoulders Display")
            ? Font.custom("Big Shoulders Display", fixedSize: tam).weight(.heavy)
            : Font.system(size: tam, weight: .heavy).width(.compressed)
    }

    /// El texto: Work Sans, que crece con el tamaño de letra del iPhone.
    static func letra(_ tam: CGFloat, peso: Font.Weight = .regular, relativo: Font.TextStyle = .body) -> Font {
        Letras.lista("Work Sans")
            ? Font.custom("Work Sans", size: tam, relativeTo: relativo).weight(peso)
            : Font.system(size: tam, weight: peso)
    }

    /// 1240 → «1.240» (con punto también en las de cuatro cifras, como en las maquetas).
    static func miles(_ x: Double) -> String {
        let n = Int(x.rounded())
        let cifras = String(abs(n))
        var grupos: [String] = []
        var resto = Substring(cifras)
        while resto.count > 3 { grupos.insert(String(resto.suffix(3)), at: 0); resto = resto.dropLast(3) }
        grupos.insert(String(resto), at: 0)
        return (n < 0 ? "-" : "") + grupos.joined(separator: ".")
    }

    /// 25.04 → «25,0».
    static func coma(_ x: Double, _ decimales: Int = 1) -> String {
        String(format: "%.\(decimales)f", x).replacingOccurrences(of: ".", with: ",")
    }
}
