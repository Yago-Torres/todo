import SwiftUI
import AppIntents
import UIKit

/// Freno de apps. Sin cuenta de pago no hay API de Tiempo de uso (FamilyControls), así que va con Atajos:
/// una automatización «Al abrir Instagram» → acción «Frenar app» de Tom (nombre libre; si no la conozco, su esquema) → «Abrir URL» con lo que devuelve.
/// Con pase (o aperturas libres que quedan) devuelve instagram://, que con Instagram ya delante no hace nada; sin pase,
/// hoy://freno?app=instagram, que abre Tom con la pantalla de freno. Entrar da un pase de unos minutos y abre la app;
/// esa apertura vuelve a disparar la automatización, pero ya con pase, así que no hay bucle.
/// Todo se queda en el iPhone (app group): lo que haces con tus apps no sale de aquí.
struct AppFrenada: Codable, Hashable, Identifiable {
    let rawValue: String   // nombre normalizado: «Brawl Stars» → brawlstars
    let nombre: String
    let esquema: String

    var id: String { rawValue }
    var enlace: URL { URL(string: esquema) ?? URL(string: "hoy://")! }
    var freno: URL { URL(string: "hoy://freno?app=\(rawValue)")! }
    /// La pantalla de freno «¿sigues?»: con el pase en marcha, enseña cuánto llevas (sin espera) y deja salir o seguir.
    var revision: URL { URL(string: "hoy://freno?app=\(rawValue)&revision=1")! }

    /// Esquemas conocidos; abrirlos no necesita LSApplicationQueriesSchemes (solo canOpenURL lo pediría).
    static let conocidas: [String: (String, String)] = [
        "instagram": ("Instagram", "instagram://"), "tiktok": ("TikTok", "snssdk1233://"),
        "youtube": ("YouTube", "youtube://"), "x": ("X", "twitter://"), "twitter": ("X", "twitter://"),
        "facebook": ("Facebook", "fb://"), "reddit": ("Reddit", "reddit://"), "whatsapp": ("WhatsApp", "whatsapp://"),
        "twitch": ("Twitch", "twitch://"), "threads": ("Threads", "barcelona://"), "bereal": ("BeReal", "bereal://"),
        "telegram": ("Telegram", "tg://"), "snapchat": ("Snapchat", "snapchat://"), "pinterest": ("Pinterest", "pinterest://"),
        "discord": ("Discord", "discord://"), "linkedin": ("LinkedIn", "linkedin://"), "netflix": ("Netflix", "nflx://"),
        "spotify": ("Spotify", "spotify://"), "tinder": ("Tinder", "tinder://"),
        "brawlstars": ("Brawl Stars", "brawlstars://"), "clashroyale": ("Clash Royale", "clashroyale://"),
        "clashofclans": ("Clash of Clans", "clashofclans://"),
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

    init(rawValue: String, nombre: String, esquema: String) {
        self.rawValue = rawValue; self.nombre = nombre; self.esquema = esquema
    }

    /// Lo que escribes en Atajos: nombre libre y, si no la conozco, su enlace (brawlstars://…).
    static func resuelve(nombre: String, esquema: String?) -> AppFrenada? {
        let clave = normaliza(nombre)
        guard !clave.isEmpty else { return nil }
        var e = esquema?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if !e.isEmpty, !e.contains(":") { e += "://" }
        if let c = conocidas[clave] {
            return AppFrenada(rawValue: clave, nombre: c.0, esquema: e.isEmpty ? c.1 : e)
        }
        if e.isEmpty { e = Freno.apps()[clave]?.esquema ?? "" }
        guard !e.isEmpty else { return nil }
        return AppFrenada(rawValue: clave, nombre: nombre.trimmingCharacters(in: .whitespaces), esquema: e)
    }
}

/// Lo de un día con una app.
struct ContadorFreno: Codable, Equatable {
    var aperturas = 0   // veces que saltó la automatización sin pase
    var entradas = 0    // veces que dijiste «Entrar»
    var renuncias = 0   // veces que dijiste «Mejor no»
    var minutos = 0     // minutos de pase concedidos
    var segundos = 0    // uso real: de abrirla a cerrarla (automatización «Al cerrar» → «App cerrada»)

    var minutosReales: Int { (segundos + 30) / 60 }

    init() {}

    // los registros de antes no traen «segundos»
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
    private static func clavePase(_ app: AppFrenada) -> String { "freno.pase.\(app.rawValue)" }

    static var minutosPase: Int { max(1, Almacen.defaults.object(forKey: "freno.minutos") as? Int ?? 5) }
    /// La espera de la primera entrada de la hora y lo que crece con cada entrada más en esa misma hora.
    static var esperaInicial: Int { max(1, Almacen.defaults.object(forKey: "freno.esperaInicial") as? Int ?? 5) }
    static var esperaPaso: Int { max(0, Almacen.defaults.object(forKey: "freno.esperaPaso") as? Int ?? 3) }

    private static func claveEntradas(_ app: AppFrenada) -> String { "freno.entradas.\(app.rawValue)" }

    /// Las veces que has dado a «Entrar» en esta app durante la hora de reloj en curso (de 17:00 a 17:59…).
    static func entradasEnEstaHora(_ app: AppFrenada) -> Int {
        let cal = Calendar.current
        guard let inicioHora = cal.dateInterval(of: .hour, for: Date())?.start else { return 0 }
        let marcas = Almacen.defaults.array(forKey: claveEntradas(app)) as? [Double] ?? []
        return marcas.filter { $0 >= inicioHora.timeIntervalSince1970 }.count
    }

    /// Apunta la hora de un «Entrar» (solo se guardan las de hoy).
    private static func apuntaEntrada(_ app: AppFrenada) {
        let inicioDia = Calendar.current.startOfDay(for: Date()).timeIntervalSince1970
        var marcas = (Almacen.defaults.array(forKey: claveEntradas(app)) as? [Double] ?? []).filter { $0 >= inicioDia }
        marcas.append(Date().timeIntervalSince1970)
        Almacen.defaults.set(marcas, forKey: claveEntradas(app))
    }
    static var libresAlDia: Int { max(0, Almacen.defaults.object(forKey: "freno.libres") as? Int ?? 0) }

    // MARK: modo noche (lo pidió Yago el 20/11): de noche el freno aprieta más
    /// Entre «desde» y «hasta» (23-7 por defecto): sin aperturas libres, el doble de espera (mínimo 20 s, tope 60) y
    /// pases de 2 minutos como mucho. Se apaga en Configurar → Freno.
    static var nocheActiva: Bool { Almacen.defaults.object(forKey: "freno.noche") as? Bool ?? true }
    static var nocheDesde: Int { Almacen.defaults.object(forKey: "freno.nocheDesde") as? Int ?? 23 }
    static var nocheHasta: Int { Almacen.defaults.object(forKey: "freno.nocheHasta") as? Int ?? 7 }
    static var esDeNoche: Bool {
        guard nocheActiva else { return false }
        let h = Calendar.current.component(.hour, from: Date())
        return nocheDesde > nocheHasta ? (h >= nocheDesde || h < nocheHasta) : (h >= nocheDesde && h < nocheHasta)
    }
    /// Los minutos de pase que tocan ahora (de noche, 2 como mucho).
    static var paseAhora: Int { esDeNoche ? min(2, minutosPase) : minutosPase }
    /// Minutos de uso real al día por app (0: sin límite). Pasado, la espera es la máxima y no hay aperturas libres.
    static var limiteDiario: Int { max(0, Almacen.defaults.object(forKey: "freno.limite") as? Int ?? 0) }

    static func pasadoDeLimite(_ app: AppFrenada) -> Bool {
        limiteDiario > 0 && deHoy(app).segundos >= limiteDiario * 60
    }

    private static func claveAbierta(_ app: AppFrenada) -> String { "freno.abierta.\(app.rawValue)" }

    /// Cuando se puso a contar el rato de ahora (nil: no se sabe o es de hace más de 4 h).
    static func inicio(_ app: AppFrenada) -> Date? {
        let t = Almacen.defaults.double(forKey: claveAbierta(app))
        guard t > 0, Date().timeIntervalSince1970 - t < 4 * 3600 else { return nil }
        return Date(timeIntervalSince1970: t)
    }

    /// Los minutos que llevas con la app abierta desde que entraste.
    static func llevados(_ app: AppFrenada) -> Int {
        guard let d = inicio(app) else { return 0 }
        return max(0, Int(Date().timeIntervalSince(d) / 60))
    }

    /// La app ha pasado a primer plano (con pase): desde aquí cuenta el uso real.
    private static func marcaAbierta(_ app: AppFrenada) {
        if inicio(app) == nil {
            Almacen.defaults.set(Date().timeIntervalSince1970, forKey: claveAbierta(app))
        }
    }

    /// Entrada nueva (pase nuevo): el rato vuelve a contar desde ahora, aunque la sesión anterior no se cerrara.
    private static func iniciaSesion(_ app: AppFrenada) {
        Almacen.defaults.set(Date().timeIntervalSince1970, forKey: claveAbierta(app))
    }

    /// Lo que hace «App cerrada»: suma el rato desde que se abrió (si es creíble: menos de 4 h) al día en que se abrió.
    static func alCerrar(_ app: AppFrenada) {
        let desde = Almacen.defaults.double(forKey: claveAbierta(app))
        Almacen.defaults.removeObject(forKey: claveAbierta(app))
        FrenoAvisos.cancela(app)   // cerrada: ya no hay que preguntar «¿sigues?»
        Almacen.defaults.removeObject(forKey: clavePase(app))   // y la próxima vez que la abras, Tom pregunta otra vez
        guard desde > 0 else { return }
        let segundos = Int(Date().timeIntervalSince1970 - desde)
        guard segundos > 0, segundos < 4 * 3600 else { return }
        recuerda(app)
        apunta(app) { $0.segundos += segundos }
    }

    /// Manda al servidor el rato de cada app de los últimos 8 días (POST /api/pantalla/dias): con eso se marca solo el
    /// hábito del móvil («< 2 horas de móvil inútil»). Los días desde el primero con registro van todos, aunque sea
    /// sin uso (un día sin nada es un día bueno); los de antes no, que entonces el freno aún no contaba.
    static func sincroniza() async {
        let r = registro()
        guard let primero = r.keys.min() else { return }
        let nombres = apps()
        var dias: [String: [String: [String: Int]]] = [:]
        for atras in 0..<8 {
            guard let fecha = Calendar.current.date(byAdding: .day, value: -atras, to: Date()) else { continue }
            let d = Fecha.dia(fecha)
            guard d >= primero else { continue }
            var dia: [String: [String: Int]] = [:]
            for (clave, c) in r[d] ?? [:] where c.segundos > 0 || c.entradas > 0 {
                dia[nombres[clave]?.nombre ?? clave] = ["n": max(c.entradas, 1), "s": c.segundos, "no": c.renuncias]
            }
            dias[d] = dia
        }
        _ = try? await API.datos("/api/pantalla/dias", metodo: "POST", json: ["dias": dias])
        await Ladrillo.sincroniza()   // los ratos que no llegaron al quitarlo
    }

    private static var hoy: String { Fecha.dia(Date()) }

    /// Las apps que han pasado por la acción, para que la pantalla de freno sepa su nombre y su enlace.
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

    static func pase(_ app: AppFrenada) -> Date? {
        let hasta = Almacen.defaults.double(forKey: clavePase(app))
        return hasta > Date().timeIntervalSince1970 ? Date(timeIntervalSince1970: hasta) : nil
    }

    private static func daPase(_ app: AppFrenada, minutos: Int) {
        Almacen.defaults.set(Date().addingTimeInterval(Double(minutos) * 60).timeIntervalSince1970, forKey: clavePase(app))
    }

    /// Lo que hace la acción de Atajos: el enlace que hay que abrir ahora.
    /// El pase vale para la apertura que viene justo detrás de «Entrar» (o de «N min más» / una apertura libre):
    /// 20 s para que la automatización, que salta otra vez al abrirse la app desde Tom, la deje pasar. Si sales y
    /// vuelves a entrar, aunque queden minutos de pase, Tom vuelve a preguntar (Yago, 13/11). Los minutos siguen
    /// sirviendo para los «¿sigues?» y la isla.
    private static func claveVentana(_ app: AppFrenada) -> String { "freno.ventana.\(app.rawValue)" }
    static func abreVentana(_ app: AppFrenada) {
        Almacen.defaults.set(Date().addingTimeInterval(20).timeIntervalSince1970, forKey: claveVentana(app))
    }
    private static func enVentana(_ app: AppFrenada) -> Bool {
        Almacen.defaults.double(forKey: claveVentana(app)) > Date().timeIntervalSince1970
    }

    static func alAbrir(_ app: AppFrenada) -> URL {
        recuerda(app)
        // Con el ladrillo puesto no hay pase que valga: siempre a la pantalla de Ladrillo (Ladrillo.swift)
        if Ladrillo.activo {
            apunta(app) { $0.aperturas += 1 }
            Ladrillo.apuntaIntento(app.nombre)
            return app.freno
        }
        if pase(app) != nil, enVentana(app) { marcaAbierta(app); return app.enlace }
        apunta(app) { $0.aperturas += 1 }
        if deHoy(app).aperturas <= libresAlDia, !pasadoDeLimite(app), !esDeNoche {
            daPase(app, minutos: minutosPase)
            abreVentana(app)
            apunta(app) { $0.minutos += minutosPase }
            iniciaSesion(app)
            return app.enlace
        }
        return app.freno
    }

    /// Lo que hace la acción de Atajos: lo mismo que alAbrir y, si ha empezado un pase nuevo, programa sus «¿sigues?».
    static func alAbrirConAvisos(_ app: AppFrenada) async -> URL {
        let tenia = pase(app) != nil
        let url = alAbrir(app)
        if !tenia, url != app.freno { await FrenoAvisos.programa(app) }
        return url
    }

    /// «5 min más» (del aviso o de la pantalla de revisión): amplía el pase sin abrir la app.
    static func amplia(_ app: AppFrenada, minutos: Int) async {
        let base = max(Date(), pase(app) ?? Date())
        let hasta = base.addingTimeInterval(Double(minutos) * 60)
        Almacen.defaults.set(hasta.timeIntervalSince1970, forKey: clavePase(app))
        apunta(app) { $0.minutos += minutos }
        marcaAbierta(app)
        abreVentana(app)
        await FrenoAvisos.programa(app)
        await MainActor.run { Isla.pase(app, hasta: hasta) }
    }

    /// Desde la pantalla de revisión: sigues, con minutos más, y vuelves a la app.
    static func sigue(_ app: AppFrenada, minutos: Int) {
        Task { @MainActor in
            await amplia(app, minutos: minutos)
            _ = await UIApplication.shared.open(app.enlace)
        }
    }

    /// Desde la pantalla de revisión: lo dejas. Se acaba el pase, se cuenta lo que llevabas y no vuelve a preguntar.
    static func dejala(_ app: AppFrenada) {
        Almacen.defaults.removeObject(forKey: clavePase(app))
        alCerrar(app)
        apunta(app) { $0.renuncias += 1 }
        Task { @MainActor in Isla.terminaPase() }
    }

    /// Si la pantalla se abrió desde un «¿sigues?» (hoy://freno?…&revision=1). Se lee una vez.
    static var revision = false

    /// Primera entrada de la hora: la espera inicial (5 s); cada entrada más en la misma hora, +3 s; tope 30.
    /// Al cambiar la hora vuelve a empezar. Pasado el límite diario, 30 directamente.
    static func espera(_ app: AppFrenada) -> Int {
        let normal = pasadoDeLimite(app) ? 30 : min(30, esperaInicial + esperaPaso * entradasEnEstaHora(app))
        return esDeNoche ? min(60, max(20, normal * 2)) : normal
    }

    static func entra(_ app: AppFrenada, minutos: Int) {
        daPase(app, minutos: minutos)
        abreVentana(app)
        apuntaEntrada(app)
        apunta(app) { $0.entradas += 1; $0.minutos += minutos }
        iniciaSesion(app)
        Task { @MainActor in
            await FrenoAvisos.programa(app)           // «Llevas 5 min… ¿sigues?» a los 5, 10, 15…
            Isla.pase(app, hasta: pase(app) ?? Date().addingTimeInterval(Double(minutos) * 60))   // «Instagram · 4:59» en la isla
            _ = await UIApplication.shared.open(app.enlace)
        }
    }

    static func renuncia(_ app: AppFrenada) {
        apunta(app) { $0.renuncias += 1 }
        FrenoAvisos.cancela(app)
    }
}

/// La acción de Atajos. No abre Tom: devuelve el enlace para la acción «Abrir URL» que va detrás.
struct FrenoIntent: AppIntent {
    static var title: LocalizedStringResource = "Frenar app"
    static var description = IntentDescription("Para la automatización «Al abrir una app»: pon detrás «Abrir URL» con el resultado. Con pase no pasa nada; sin pase, Tom te pregunta si de verdad quieres entrar.")
    static var openAppWhenRun = false

    @Parameter(title: "App", description: "El nombre de la app, tal cual: Instagram, TikTok, Brawl Stars…")
    var app: String

    @Parameter(title: "Enlace", description: "Solo si Tom no conoce la app: su esquema de URL, como brawlstars://")
    var enlace: String?

    static var parameterSummary: some ParameterSummary {
        Summary("Frenar \(\.$app)") { \.$enlace }
    }

    func perform() async throws -> some IntentResult & ReturnsValue<URL> {
        guard let frenada = AppFrenada.resuelve(nombre: app, esquema: enlace) else {
            throw FrenoError.sinEnlace(app)
        }
        return .result(value: await Freno.alAbrirConAvisos(frenada))
    }
}

enum FrenoError: Error, CustomLocalizedStringResourceConvertible {
    case sinEnlace(String)
    var localizedStringResource: LocalizedStringResource {
        switch self {
        case .sinEnlace(let app):
            "No sé cómo abrir «\(app)». Pon su esquema de URL en «Enlace» (por ejemplo, brawlstars://)."
        }
    }
}

/// La segunda automatización, «Al cerrar la app»: con ella Tom mide el uso real (de abrir a cerrar).
struct FrenoCerradaIntent: AppIntent {
    static var title: LocalizedStringResource = "App cerrada"
    static var description = IntentDescription("Para la automatización «Al cerrar una app»: Tom suma el rato que la has tenido abierta. Pon el mismo nombre que en «Frenar app».")
    static var openAppWhenRun = false

    @Parameter(title: "App", description: "El mismo nombre que en «Frenar app»")
    var app: String

    static var parameterSummary: some ParameterSummary { Summary("Cerrada \(\.$app)") }

    func perform() async throws -> some IntentResult {
        let clave = AppFrenada.normaliza(app)
        let frenada = Freno.apps()[clave] ?? AppFrenada.resuelve(nombre: app, esquema: nil)
            ?? AppFrenada(rawValue: clave, nombre: app, esquema: "")
        Freno.alCerrar(frenada)
        await MainActor.run { Isla.terminaPase() }
        await Freno.sincroniza()
        return .result()
    }
}

/// La pantalla que sale con hoy://freno?app=…: respira unos segundos y luego decides.
struct PantallaFreno: View {
    let app: AppFrenada
    let cerrar: () -> Void

    @State private var queda: Int
    @State private var respira = false
    /// Venimos de un «¿sigues?»: sin espera, enseña cuánto llevas y deja salir o seguir.
    private let revision: Bool
    private let llevas: Int
    private let contador: ContadorFreno
    private let enLadrillo: Bool
    private let reloj = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

    init(app: AppFrenada, cerrar: @escaping () -> Void) {
        self.app = app
        self.cerrar = cerrar
        let rev = Freno.revision
        Freno.revision = false
        revision = rev
        llevas = Freno.llevados(app)
        _queda = State(initialValue: rev ? 0 : Freno.espera(app))
        contador = Freno.deHoy(app)
        enLadrillo = Ladrillo.activo
    }

    var body: some View {
        if enLadrillo {
            PantallaLadrillo(app: app) { Freno.renuncia(app); cerrar() }
        } else {
            normal
        }
    }

    private var normal: some View {
        VStack(spacing: 28) {
            Spacer()
            Text(app.nombre)
                .font(.largeTitle.bold())
            if revision {
                Text(llevas > 0 ? "Llevas \(llevas) min en \(app.nombre)" : "Acabas de entrar en \(app.nombre)")
                    .font(.title3.weight(.semibold))
                    .multilineTextAlignment(.center)
            }
            Text(resumen)
                .font(.callout)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            ZStack {
                Circle()
                    .fill(Tema.acento.opacity(0.18))
                    .frame(width: 180, height: 180)
                    .scaleEffect(respira ? 1 : 0.55)
                Text(queda > 0 ? "\(queda)" : "¿Seguro?")
                    .font(queda > 0 ? .system(size: 44, weight: .semibold, design: .monospaced) : .title2.bold())
                    .contentTransition(.numericText())
            }
            .frame(height: 200)
            .accessibilityElement(children: .combine)
            Text(queda > 0 ? (respira ? "Suelta el aire…" : "Coge aire…") : "Respira y decide")
                .foregroundStyle(.secondary)
            if Freno.esDeNoche {
                Label("Modo noche: más espera y pases de \(Freno.paseAhora) min. Mañana lo verás igual.", systemImage: "moon.stars")
                    .font(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.center)
                    .padding(.horizontal, 32)
            }
            Spacer()
            VStack(spacing: 12) {
                Button {
                    if revision { Freno.dejala(app) } else { Freno.renuncia(app) }
                    Haptica.shared.toca("marcar")
                    cerrar()
                } label: {
                    Text(revision ? "Mejor lo dejo" : "Mejor no").frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .foregroundStyle(Tema.acentoTexto)
                .controlSize(.large)

                Button {
                    if revision { Freno.sigue(app, minutos: Freno.paseAhora) } else { Freno.entra(app, minutos: Freno.paseAhora) }
                    cerrar()
                } label: {
                    Text(revision ? "Seguir \(Freno.paseAhora) min más" : "Entrar \(Freno.paseAhora) min")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .controlSize(.large)
                .disabled(queda > 0)
            }
            .padding(.horizontal, 24)
            .padding(.bottom, 24)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Tema.fondo.ignoresSafeArea())
        .onAppear {
            withAnimation(.easeInOut(duration: 4).repeatForever(autoreverses: true)) { respira = true }
        }
        .onReceive(reloj) { _ in
            guard queda > 0 else { return }
            withAnimation { queda -= 1 }
        }
    }

    private var resumen: String {
        var partes = ["Hoy la has abierto \(contador.aperturas) \(contador.aperturas == 1 ? "vez" : "veces")"]
        if contador.entradas > 0 { partes.append("has entrado \(contador.entradas) (\(contador.minutos) min)") }
        if contador.renuncias > 0 { partes.append("y lo has dejado \(contador.renuncias)") }
        var texto = partes.joined(separator: ", ") + "."
        if contador.segundos > 0 {
            texto += "\nUso real hoy: \(contador.minutosReales) min"
            if Freno.limiteDiario > 0 {
                texto += contador.segundos >= Freno.limiteDiario * 60
                    ? " (te has pasado de los \(Freno.limiteDiario) que te pusiste)."
                    : " de \(Freno.limiteDiario)."
            } else {
                texto += "."
            }
        }
        return texto
    }
}

/// En Configurar: los ajustes del freno, lo de hoy y cómo se monta la automatización.
struct SeccionFreno: View {
    @AppStorage("freno.minutos", store: Almacen.defaults) private var minutos = 5
    @AppStorage("freno.esperaInicial", store: Almacen.defaults) private var esperaInicial = 5
    @AppStorage("freno.esperaPaso", store: Almacen.defaults) private var esperaPaso = 3
    @AppStorage("freno.libres", store: Almacen.defaults) private var libres = 0
    @AppStorage("freno.limite", store: Almacen.defaults) private var limite = 0
    @AppStorage("freno.avisos", store: Almacen.defaults) private var avisos = true
    @AppStorage("freno.avisoCada", store: Almacen.defaults) private var avisoCada = 5
    @AppStorage("freno.avisoVeces", store: Almacen.defaults) private var avisoVeces = 3
    @AppStorage("freno.noche", store: Almacen.defaults) private var noche = true
    @AppStorage("freno.nocheDesde", store: Almacen.defaults) private var nocheDesde = 23
    @AppStorage("freno.nocheHasta", store: Almacen.defaults) private var nocheHasta = 7
    @State private var ayuda = false

    var body: some View {
        Section {
            Stepper("Pase al entrar: \(minutos) min", value: $minutos, in: 1...60)
            Toggle("Modo noche: más estricto", isOn: $noche)
            if noche {
                Stepper("Desde las \(nocheDesde):00", value: $nocheDesde, in: 18...23)
                Stepper("Hasta las \(nocheHasta):00", value: $nocheHasta, in: 4...10)
            }
            Stepper("Espera inicial: \(esperaInicial) s", value: $esperaInicial, in: 1...30)
            Stepper("Cada vez más: +\(esperaPaso) s", value: $esperaPaso, in: 0...10)
            Stepper("Aperturas libres al día: \(libres)", value: $libres, in: 0...20)
            Stepper(limite == 0 ? "Límite diario: sin límite" : "Límite diario: \(limite) min",
                    value: $limite, in: 0...240, step: 5)
            Toggle("Preguntarme «¿sigues?» dentro", isOn: $avisos)
            if avisos {
                Stepper("Cada \(avisoCada) min", value: $avisoCada, in: 1...30)
                Stepper("Hasta \(avisoVeces) \(avisoVeces == 1 ? "aviso" : "avisos") (\(FrenoAvisos.resumenMinutos(cada: avisoCada, veces: avisoVeces)))",
                        value: $avisoVeces, in: 1...6)
            }
            let hoy = Freno.apps().values.sorted { $0.nombre < $1.nombre }.map { ($0, Freno.deHoy($0)) }.filter { $0.1.aperturas > 0 }
            ForEach(hoy, id: \.0) { app, c in
                LabeledContent(app.nombre, value: c.segundos > 0
                               ? "\(c.minutosReales) min de uso · \(c.aperturas) aperturas · \(c.entradas) entradas"
                               : "\(c.aperturas) aperturas · \(c.entradas) entradas · \(c.minutos) min de pase")
                    .font(.callout)
            }
            DisclosureGroup("Cómo se activa", isExpanded: $ayuda) {
                Text("""
                Una vez por app, en Atajos → Automatización → Nueva → App:
                1. Elige la app (Instagram…), marca «Se abre» y «Ejecutar inmediatamente».
                2. Añade la acción «Frenar app» de Tom (búscala: no está entre los recuadros) y escribe el nombre de la app. Si Tom no la conoce, te pedirá su enlace en «Enlace» (p. ej. brawlstars://).
                3. Añade «Abrir URL» (la de Atajos): coge sola el resultado de la anterior.
                Sin pase, se abre Tom y te pregunta. La primera vez de cada hora esperas \(esperaInicial) s; cada vez que vuelves a entrar en esa misma hora, \(esperaPaso) s más (hasta 30). Al cambiar la hora vuelve a empezar.

                Con la app abierta, Tom te avisa a los \(FrenoAvisos.resumenMinutos(cada: avisoCada, veces: avisoVeces)) min: «Salir» te trae aquí a pensártelo y «\(Freno.minutosPase) min más» amplía el pase sin abrir la app. En la isla dinámica, al llegar el momento, el pase pasa a «¿sigues?» con un botón «Salir». Si cierras la app (o dices «Mejor no») los avisos se cancelan. iOS no deja que una app te saque de otra a la fuerza: son avisos, no un muro. Cuando acaba el pase y la app sigue abierta, la siguiente vez que la abras vuelve a salir el freno.

                Para medir el uso real (y el límite diario), otra automatización por app:
                App → la misma, marca solo «Se cierra» y «Ejecutar inmediatamente» → acción «App cerrada» de Tom con el mismo nombre. Con ella además se cancelan los avisos pendientes al salir.

                Como refuerzo que sí corta de verdad, usa los Ajustes de iOS → Tiempo de uso → Límites de apps: al llegar al límite, iOS bloquea la app y solo la desbloquea con tu código.
                """)
                .font(.callout)
                .foregroundStyle(.secondary)
            }
        } header: {
            Text("Freno de apps")
        } footer: {
            Text("Lo que abres no sale del iPhone. Para un bloqueo que no se pueda saltar, usa además Tiempo de uso → Límites de apps.")
        }
    }
}
