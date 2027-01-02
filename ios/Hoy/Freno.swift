import SwiftUI
import AppIntents
import UIKit

/// Uso de apps (antes «Freno»). Sin cuenta de pago no hay API de Tiempo de uso (FamilyControls), así que va con Atajos.
/// Desde el 16/12 Tom ya no se pone en medio: la espera y el «Entrar» rompían los enlaces (un post de Reddit acababa en
/// la portada) y se sentía precario. Ahora cada cosa la hace quien la hace bien:
/// · El bloqueo de verdad, iOS: Tiempo de uso → Límites de apps y Tiempo de inactividad.
/// · Desde el 02/01/2027 Tom ya no mide (no funcionaba, y Yago no lo quiere): el tiempo de uso llega con una captura de
///   Tiempo de uso cada domingo (TiempoDeUso.swift). «Abrir app» y «App cerrada» siguen existiendo para que las
///   automatizaciones viejas no den error, pero no cuentan nada ni mandan nada al servidor.
/// · Con el Ladrillo puesto (Ladrillo.swift), «Abrir app» devuelve hoy://freno?app=…, y la automatización lo abre con
///   «Si (tiene algún valor) → Abrir URL»: sale la pantalla del Ladrillo. Sin Ladrillo devuelve un texto vacío y no pasa nada.
struct AppFrenada: Codable, Hashable, Identifiable {
    let rawValue: String   // nombre normalizado: «Brawl Stars» → brawlstars
    let nombre: String
    let esquema: String    // ya no se usa (era para volver a la app al «Entrar»); se queda por los datos guardados

    var id: String { rawValue }
    /// La pantalla del Ladrillo para esta app.
    var freno: URL { URL(string: "hoy://freno?app=\(rawValue)")! }

    /// Nombres bonitos de las conocidas (lo que escribas en Atajos vale igual).
    static let conocidas: [String: String] = [
        "instagram": "Instagram", "tiktok": "TikTok", "youtube": "YouTube", "x": "X", "twitter": "X",
        "facebook": "Facebook", "reddit": "Reddit", "whatsapp": "WhatsApp", "twitch": "Twitch", "threads": "Threads",
        "bereal": "BeReal", "telegram": "Telegram", "snapchat": "Snapchat", "pinterest": "Pinterest", "discord": "Discord",
        "linkedin": "LinkedIn", "netflix": "Netflix", "spotify": "Spotify", "tinder": "Tinder",
        "brawlstars": "Brawl Stars", "clashroyale": "Clash Royale", "clashofclans": "Clash of Clans",
        "traderepublic": "Trade Republic",
    ]

    static func normaliza(_ texto: String) -> String {
        texto.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
            .lowercased().filter { $0.isLetter || $0.isNumber }
    }

    /// La que ya pasó por la acción de Atajos (se guarda al ejecutarla).
    init?(rawValue: String) {
        guard let a = Freno.apps()[rawValue] else { return nil }
        self = a
    }

    init(rawValue: String, nombre: String, esquema: String = "") {
        self.rawValue = rawValue; self.nombre = nombre; self.esquema = esquema
    }

    /// Lo que escribes en Atajos: el nombre de la app, tal cual.
    static func resuelve(nombre: String) -> AppFrenada? {
        let clave = normaliza(nombre)
        guard !clave.isEmpty else { return nil }
        if let a = Freno.apps()[clave] { return a }
        return AppFrenada(rawValue: clave, nombre: conocidas[clave] ?? nombre.trimmingCharacters(in: .whitespaces))
    }
}

/// Lo de un día con una app.
struct ContadorFreno: Codable, Equatable {
    var aperturas = 0   // veces que la has abierto (o que se topó con el Ladrillo)
    var entradas = 0    // del freno de antes («Entrar»); ya no sube
    var renuncias = 0   // «Lo dejo» en un «¿sigues?» (o salir de la pantalla del Ladrillo)
    var minutos = 0     // del freno de antes (minutos de pase); ya no sube
    var segundos = 0    // uso real: de abrirla a cerrarla

    var minutosReales: Int { (segundos + 30) / 60 }

    init() {}

    // los registros de antes no traen todos los campos
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        aperturas = try c.decodeIfPresent(Int.self, forKey: .aperturas) ?? 0
        entradas = try c.decodeIfPresent(Int.self, forKey: .entradas) ?? 0
        renuncias = try c.decodeIfPresent(Int.self, forKey: .renuncias) ?? 0
        minutos = try c.decodeIfPresent(Int.self, forKey: .minutos) ?? 0
        segundos = try c.decodeIfPresent(Int.self, forKey: .segundos) ?? 0
    }
}

enum Freno {
    private static let claveRegistro = "freno.registro"
    private static func claveAbierta(_ app: AppFrenada) -> String { "freno.abierta.\(app.rawValue)" }

    /// Cuando se puso a contar el rato de ahora (nil: no se sabe o es de hace más de 4 h).
    static func inicio(_ app: AppFrenada) -> Date? {
        let t = Almacen.defaults.double(forKey: claveAbierta(app))
        guard t > 0, Date().timeIntervalSince1970 - t < 4 * 3600 else { return nil }
        return Date(timeIntervalSince1970: t)
    }

    /// Los minutos que llevas con la app abierta.
    static func llevados(_ app: AppFrenada) -> Int {
        guard let d = inicio(app) else { return 0 }
        return max(0, Int(Date().timeIntervalSince(d) / 60))
    }

    /// Lo que hace «Abrir app»: solo con el Ladrillo puesto devuelve su pantalla; si no, "" y no pasa nada.
    static func alAbrir(_ app: AppFrenada) async -> String {
        guard Ladrillo.activo else { return "" }
        recuerda(app)
        apunta(app) { $0.aperturas += 1 }
        Ladrillo.apuntaIntento(app.nombre)
        return app.freno.absoluteString
    }

    /// Lo que hace «App cerrada»: ya nada que contar; quita un «¿sigues?» que quedara de antes.
    static func alCerrar(_ app: AppFrenada) {
        Almacen.defaults.removeObject(forKey: claveAbierta(app))
        FrenoAvisos.cancela(app)
    }

    /// «Lo dejo» en un «¿sigues?»: se cuenta lo que llevabas y que lo dejaste (Tom se pone delante).
    static func dejala(_ app: AppFrenada) {
        alCerrar(app)
        apunta(app) { $0.renuncias += 1 }
    }

    /// Salir de la pantalla del Ladrillo.
    static func renuncia(_ app: AppFrenada) {
        apunta(app) { $0.renuncias += 1 }
        FrenoAvisos.cancela(app)
    }

    private static var hoy: String { Fecha.dia(Date()) }

    /// Las apps que han pasado por la acción, con su nombre.
    static func apps() -> [String: AppFrenada] {
        guard let datos = Almacen.defaults.data(forKey: "freno.apps"),
              let r = try? JSONDecoder().decode([String: AppFrenada].self, from: datos) else { return [:] }
        return r
    }

    static func recuerda(_ app: AppFrenada) {
        var r = apps()
        guard r[app.rawValue] != app else { return }
        r[app.rawValue] = app
        if let datos = try? JSONEncoder().encode(r) { Almacen.defaults.set(datos, forKey: "freno.apps") }
    }

    /// {dia: {app: contador}}, solo los últimos 30 días.
    static func registro() -> [String: [String: ContadorFreno]] {
        guard let datos = Almacen.defaults.data(forKey: claveRegistro),
              let r = try? JSONDecoder().decode([String: [String: ContadorFreno]].self, from: datos) else { return [:] }
        return r
    }

    private static func guarda(_ r: [String: [String: ContadorFreno]]) {
        let limite = Fecha.dia(Calendar.current.date(byAdding: .day, value: -30, to: Date()) ?? Date())
        let recortado = r.filter { $0.key >= limite }
        if let datos = try? JSONEncoder().encode(recortado) { Almacen.defaults.set(datos, forKey: claveRegistro) }
    }

    static func deHoy(_ app: AppFrenada) -> ContadorFreno { registro()[hoy]?[app.rawValue] ?? ContadorFreno() }

    private static func apunta(_ app: AppFrenada, _ cambio: (inout ContadorFreno) -> Void) {
        var r = registro()
        var c = r[hoy]?[app.rawValue] ?? ContadorFreno()
        cambio(&c)
        r[hoy, default: [:]][app.rawValue] = c
        guarda(r)
    }
}

/// La acción de Atajos para «Se abre». No abre Tom: devuelve un texto (vacío casi siempre) para el «Si → Abrir URL».
struct AperturaIntent: AppIntent {
    static var title: LocalizedStringResource = "Abrir app"
    static var description = IntentDescription("Para la automatización «Al abrir una app», solo si quieres que el Ladrillo bloquee esa app: con el Ladrillo puesto devuelve el enlace a su pantalla (ponle detrás «Si (Resultado) tiene algún valor → Abrir URL»). Sin él no hace nada. Ya no mide el uso.")
    static var openAppWhenRun = false

    @Parameter(title: "App", description: "El nombre de la app, tal cual: Reddit, Instagram, Brawl Stars…")
    var app: String

    static var parameterSummary: some ParameterSummary { Summary("Abierta \(\.$app)") }

    func perform() async throws -> some IntentResult & ReturnsValue<String> {
        guard let a = AppFrenada.resuelve(nombre: app) else { return .result(value: "") }
        return .result(value: await Freno.alAbrir(a))
    }
}

/// La acción para «Se cierra». Desde el 02/01/2027 no hace nada (se queda para que las automatizaciones viejas no fallen).
struct FrenoCerradaIntent: AppIntent {
    static var title: LocalizedStringResource = "App cerrada"
    static var description = IntentDescription("Ya no hace nada: Tom no mide el uso de las apps. Puedes borrar esta automatización.")
    static var openAppWhenRun = false

    @Parameter(title: "App", description: "El mismo nombre que en «Abrir app»")
    var app: String

    static var parameterSummary: some ParameterSummary { Summary("Cerrada \(\.$app)") }

    func perform() async throws -> some IntentResult {
        guard let a = AppFrenada.resuelve(nombre: app) else { return .result() }
        Freno.alCerrar(a)
        return .result()
    }
}

/// La pantalla que sale con hoy://freno?app=…: solo con el Ladrillo puesto. Si ya no lo está, se va sola.
struct PantallaFreno: View {
    let app: AppFrenada
    let cerrar: () -> Void

    var body: some View {
        PantallaLadrillo(app: app) { Freno.renuncia(app); cerrar() }
            .onAppear { if !Ladrillo.activo { cerrar() } }
    }
}
