import SwiftUI

/// Los datos de verdad de cada isla (GET /api/mundo, series.islas), pedidos una vez; los usa el escenario del hub
/// (MundoVista). Las franjas de isla arriba de cada sección se quitaron el 31/12: el archipiélago, solo en Hoy.
@MainActor @Observable
final class DatosMundo {
    static let shared = DatosMundo()
    private(set) var islas: [String: Any] = [:]
    /// La isla a la que apunta el faro hoy ({id, motivo}) y el tiempo (sol, nubes, lluvia, nieve), de /api/mundo.
    private(set) var apunta: Any = NSNull()
    private(set) var tiempo: Any = NSNull()
    @ObservationIgnored private var ultima: Date?

    func carga() async {
        if let ultima, Date().timeIntervalSince(ultima) < 300, !islas.isEmpty { return }
        guard let r = try? await API.leeOCopia("/api/mundo"),
              let todo = try? JSONSerialization.jsonObject(with: r.datos) as? [String: Any],
              let islas = todo["islas"] as? [String: Any] else { return }
        self.islas = islas
        apunta = todo["apunta"] ?? NSNull()
        tiempo = todo["tiempo"] ?? NSNull()
        ultima = Date()
    }
}
