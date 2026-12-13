import SwiftUI
import UIKit

/// Medidas, colores y letras del hub del rediseño (docs/rediseno.md): blanco y negro con el musgo solo en lo vivo,
/// cifras y títulos en Big Shoulders Display, texto en Work Sans. Espaciado medio, esquinas suaves, cifras medianas.
/// No sigue el tema de Apariencia a propósito: el hub tiene su propio aspecto, en claro y en oscuro.
enum Hub {
    static let hueco: CGFloat = 10        // entre widgets
    static let relleno: CGFloat = 14      // dentro de cada widget
    static let margen: CGFloat = 22       // a los lados de la pantalla
    static let radioWidget: CGFloat = 16
    static let radioEscena: CGFloat = 26
    static let tamCifra: CGFloat = 52
    static let altoWidget: CGFloat = 112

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

    /// Las cifras grandes (y el saludo): Big Shoulders Display gruesa; sin ella, la del sistema estrecha y gruesa.
    static func letraCifra(_ tam: CGFloat = Hub.tamCifra) -> Font {
        Letras.lista("Big Shoulders Display")
            ? Font.custom("Big Shoulders Display", size: tam, relativeTo: .largeTitle).weight(.heavy)
            : Font.system(size: tam, weight: .heavy).width(.compressed)
    }

    /// El texto: Work Sans, que crece con el tamaño de letra del iPhone.
    static func letra(_ tam: CGFloat, peso: Font.Weight = .regular, relativo: Font.TextStyle = .body) -> Font {
        Letras.lista("Work Sans")
            ? Font.custom("Work Sans", size: tam, relativeTo: relativo).weight(peso)
            : Font.system(size: tam, weight: peso)
    }

    /// 1240 → «1.240» (con punto también en las de cuatro cifras, como en las maquetas).
    static func miles(_ n: Int) -> String {
        let cifras = String(abs(n))
        var grupos: [String] = []
        var resto = Substring(cifras)
        while resto.count > 3 { grupos.insert(String(resto.suffix(3)), at: 0); resto = resto.dropLast(3) }
        grupos.insert(String(resto), at: 0)
        return (n < 0 ? "-" : "") + grupos.joined(separator: ".")
    }

    static func euros(_ d: Double) -> String { miles(Int(d.rounded())) + " €" }

    /// Minutos → «7 h 20».
    static func horas(_ minutos: Int) -> String {
        let m = minutos % 60
        return m == 0 ? "\(minutos / 60) h" : "\(minutos / 60) h \(String(format: "%02d", m))"
    }
}

/// Un widget del hub: cuál es, su tamaño (S, media fila; M, fila entera) y si está quitado.
struct HubPieza: Codable, Hashable, Identifiable {
    var id: String
    var grande: Bool
    var oculto: Bool?
}

/// El orden y el tamaño de los widgets, guardados en este iPhone. Un widget nuevo: su línea en `todos` y su vista en
/// `HubWidget`; a quien ya tenía una disposición guardada le sale al final.
enum HubDisposicion {
    private static let clave = "hubDisposicion"
    static let todos: [(id: String, nombre: String, grande: Bool)] = [
        ("habitos", "Hábitos", false), ("racha", "Racha", false), ("gastos", "Gastado este mes", true),
        ("pendientes", "Pendientes", false), ("entreno", "Entreno", false), ("cartera", "Cartera", true),
        ("salud", "Salud", false), ("calendario", "Calendario", false),
    ]

    static func nombre(_ id: String) -> String { todos.first { $0.id == id }?.nombre ?? id }

    static func lee() -> [HubPieza] {
        var piezas: [HubPieza] = []
        if let datos = Almacen.defaults.data(forKey: clave), let guardadas = try? JSONDecoder().decode([HubPieza].self, from: datos) {
            piezas = guardadas.filter { p in todos.contains { $0.id == p.id } }
        }
        for t in todos where !piezas.contains(where: { $0.id == t.id }) { piezas.append(HubPieza(id: t.id, grande: t.grande, oculto: nil)) }
        return piezas
    }

    static func guarda(_ piezas: [HubPieza]) {
        if let datos = try? JSONEncoder().encode(piezas) { Almacen.defaults.set(datos, forKey: clave) }
    }

    /// Las filas de la rejilla: un M ocupa la fila entera; dos S seguidos la comparten.
    static func filas(_ piezas: [HubPieza]) -> [[HubPieza]] {
        var filas: [[HubPieza]] = []
        var suelto: HubPieza?
        for p in piezas {
            if p.grande {
                if let s = suelto { filas.append([s]); suelto = nil }
                filas.append([p])
            } else if let s = suelto {
                filas.append([s, p]); suelto = nil
            } else {
                suelto = p
            }
        }
        if let s = suelto { filas.append([s]) }
        return filas
    }
}
