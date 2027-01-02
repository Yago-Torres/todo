import AppIntents
import SwiftUI
import UIKit

/// Tiempo de uso con una captura (02/01/2027). Tom ya no mide las apps con Atajos (no funcionaba y Yago no lo quiere):
/// el domingo se hace una captura de Ajustes → Tiempo de uso → Ver toda la actividad (Semana) y se manda a Tom, con la
/// hoja de compartir o con esta acción de Atajos. Va a /api/foto con la pista «tiempo de uso»; el bot la lee con Claude
/// (media diaria, los días por las barras, las apps más usadas) y la Pi la guarda por semana para Salud → Móvil y la
/// revisión del domingo. La respuesta llega por Telegram, como la de cualquier captura.

/// «Mandar tiempo de uso»: para un atajo «Obtener las últimas capturas de pantalla» → esta acción, sin buscar la foto.
struct TiempoDeUsoIntent: AppIntent {
    static var title: LocalizedStringResource = "Mandar tiempo de uso"
    static var description = IntentDescription("Manda a Tom las capturas de Ajustes → Tiempo de uso (la vista Semana). Tom lee la media diaria y las apps que más usas, y te contesta por Telegram.")
    static var openAppWhenRun = false

    @Parameter(title: "Capturas", description: "Las capturas de Tiempo de uso (hasta 5)")
    var capturas: [IntentFile]

    static var parameterSummary: some ParameterSummary { Summary("Mandar \(\.$capturas) a Tom") }

    init() {}

    func perform() async throws -> some IntentResult & ProvidesDialog {
        var enviadas = 0
        for f in capturas.prefix(5) {
            guard let img = UIImage(data: f.data), let jpeg = TiempoDeUso.comprime(img) else { continue }
            try await API.mandaFoto(jpeg, pista: "tiempo de uso")
            enviadas += 1
        }
        guard enviadas > 0 else { throw APIError(mensaje: "No encuentro ninguna captura") }
        let texto = enviadas == 1 ? "Enviada: te contesto por Telegram"
                                  : "\(enviadas) capturas enviadas: te contesto por Telegram"
        return .result(dialog: "\(texto)")
    }
}

enum TiempoDeUso {
    /// Como en la hoja de compartir (FotosCompartidas): JPEG, con el lado largo en 2400 px como mucho.
    static func comprime(_ img: UIImage) -> Data? {
        let lado = max(img.size.width, img.size.height)
        guard lado > 0 else { return nil }
        let escala = min(1, 2400 / lado)
        if escala >= 1 { return img.jpegData(compressionQuality: 0.82) }
        let tam = CGSize(width: (img.size.width * escala).rounded(), height: (img.size.height * escala).rounded())
        let formato = UIGraphicsImageRendererFormat.default()
        formato.scale = 1
        let pequena = UIGraphicsImageRenderer(size: tam, format: formato).image { _ in img.draw(in: CGRect(origin: .zero, size: tam)) }
        return pequena.jpegData(compressionQuality: 0.82)
    }
}

/// En Ajustes y en Configurar: cómo se manda la captura (en el lugar del antiguo «Uso de apps»).
struct SeccionTiempoDeUso: View {
    @State private var ayuda = false

    var body: some View {
        Section {
            Text("El domingo, haz una captura de Ajustes → Tiempo de uso → Ver toda la actividad, en la vista Semana, y compártela con Tom. Si la lista de apps no cabe, manda también la de abajo.")
                .font(.callout)
            DisclosureGroup("Con un atajo", isExpanded: $ayuda) {
                Text("""
                En Atajos → + : «Obtener las últimas capturas de pantalla» (1, o 2 si mandas también la de abajo) → «Mandar tiempo de uso» de Tom. Lo pones en la pantalla de inicio o en el botón de acción y, después de la captura, un toque.

                Las automatizaciones «Abrir app» y «App cerrada» ya no miden nada: bórralas. Deja «Se abre» → «Abrir app» solo en las apps que quieras que bloquee el Ladrillo.
                """)
                .font(.callout)
                .foregroundStyle(.secondary)
            }
        } header: {
            Text("Tiempo de uso")
        } footer: {
            Text("Lo ves en Salud → Móvil y en la revisión del domingo, frente al objetivo del plan.")
        }
    }
}
