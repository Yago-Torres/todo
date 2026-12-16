import SwiftUI
import AppIntents
import UserNotifications

/// Ladrillo: el modo «brick phone» con una pegatina NFC (la de Yago se llama «fstvl-b»).
/// Automatización de Atajos «Al escanear la etiqueta NFC» → acción «Ladrillo» de Tom (alterna). Mientras está puesto,
/// las apps vigiladas («Abrir app» en Atajos, Freno.swift) llevan a la pantalla del Ladrillo, sin «Entrar»: solo se quita volviendo a
/// la pegatina (o, en Configurar, con la salida de emergencia). La acción devuelve Sí/No para que el mismo atajo ponga o
/// quite un modo de concentración «Ladrillo» y los filtros de color (blanco y negro).
/// Mientras dura: contador subiendo en la isla dinámica y la pantalla de bloqueo (Isla.ladrillo), avisos a los 30 min,
/// 1 h, 2 h… y, al quitarlo, un aviso con el rato y los intentos por app.
/// Cada rato (de poner a quitar, con las aperturas que se toparon con él) va al servidor: POST /api/ladrillo.
/// La biblioteca de apps (la página de la derecha) no se puede quitar en iOS; lo vigilado no se abre desde ahí tampoco.
enum Ladrillo {
    private static let claveInicio = "ladrillo.inicio"
    private static let claveIntentos = "ladrillo.intentos"
    private static let claveApps = "ladrillo.apps"
    private static let clavePendientes = "ladrillo.pendientes"
    private static let hitos = [30, 60, 120, 180, 240, 360, 480]   // minutos

    struct Rato: Codable, Equatable {
        let inicio: Int
        let fin: Int
        let intentos: Int
        var apps: [String: Int]? = nil   // intentos por app (los pendientes de antes no lo traen)
    }

    static var inicio: Date? {
        let t = Almacen.defaults.double(forKey: claveInicio)
        return t > 0 ? Date(timeIntervalSince1970: t) : nil
    }
    static var activo: Bool { inicio != nil }
    static var intentos: Int { Almacen.defaults.integer(forKey: claveIntentos) }
    static var intentosPorApp: [String: Int] { Almacen.defaults.dictionary(forKey: claveApps) as? [String: Int] ?? [:] }
    static var llevados: Int { inicio.map { max(0, Int(Date().timeIntervalSince($0))) } ?? 0 }

    static func activa() {
        guard !activo else { return }
        let ahora = Date()
        Almacen.defaults.set(ahora.timeIntervalSince1970, forKey: claveInicio)
        Almacen.defaults.set(0, forKey: claveIntentos)
        Almacen.defaults.removeObject(forKey: claveApps)
        programaHitos(desde: ahora)
    }

    /// Quita el ladrillo y deja el rato pendiente de mandar (menos de un minuto es un toque sin querer: no cuenta).
    @discardableResult
    static func desactiva() -> Rato? {
        guard let ini = inicio else { return nil }
        let rato = Rato(inicio: Int(ini.timeIntervalSince1970), fin: Int(Date().timeIntervalSince1970), intentos: intentos,
                        apps: intentosPorApp)
        Almacen.defaults.removeObject(forKey: claveInicio)
        Almacen.defaults.set(0, forKey: claveIntentos)
        Almacen.defaults.removeObject(forKey: claveApps)
        cancelaHitos()
        let resumen = "\(texto(rato.fin - rato.inicio)) sin distracciones · \(resumenIntentos(rato.intentos, rato.apps ?? [:]))"
        Task { @MainActor in Isla.ladrilloFuera(resumen) }
        avisa("Ladrillo fuera", resumen, id: "ladrillo.fuera")
        if rato.fin - rato.inicio >= 60 { guardaPendientes(pendientes() + [rato]) }
        return rato
    }

    /// Una app frenada se ha topado con el ladrillo.
    static func apuntaIntento(_ app: String) {
        Almacen.defaults.set(intentos + 1, forKey: claveIntentos)
        var porApp = intentosPorApp
        porApp[app, default: 0] += 1
        Almacen.defaults.set(porApp, forKey: claveApps)
        Task { @MainActor in Isla.ladrillo() }
    }

    /// «Ningún intento», «1 intento (Instagram)», «3 intentos (Instagram 2, TikTok 1)».
    static func resumenIntentos(_ n: Int = Ladrillo.intentos, _ porApp: [String: Int] = Ladrillo.intentosPorApp) -> String {
        guard n > 0 else { return "ningún intento" }
        let apps = porApp.sorted { $0.value > $1.value || ($0.value == $1.value && $0.key < $1.key) }
            .map { porApp.count == 1 && $0.value == 1 ? $0.key : "\($0.key) \($0.value)" }
        let base = n == 1 ? "1 intento" : "\(n) intentos"
        return apps.isEmpty ? base : "\(base) (\(apps.joined(separator: ", ")))"
    }

    // MARK: avisos

    private static func programaHitos(desde inicio: Date) {
        cancelaHitos()
        for m in hitos {
            let segundos = inicio.addingTimeInterval(Double(m) * 60).timeIntervalSinceNow
            guard segundos > 0 else { continue }
            avisa("Ladrillo", "Llevas \(texto(m * 60)) sin distracciones.", id: "ladrillo.hito.\(m)", tras: segundos)
        }
    }

    private static func cancelaHitos() {
        let ids = hitos.map { "ladrillo.hito.\($0)" }
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: ids)
        UNUserNotificationCenter.current().removeDeliveredNotifications(withIdentifiers: ids)
    }

    private static func avisa(_ titulo: String, _ cuerpo: String, id: String, tras segundos: Double = 1) {
        let c = UNMutableNotificationContent()
        c.title = titulo
        c.body = cuerpo
        let r = UNNotificationRequest(identifier: id, content: c,
                                      trigger: UNTimeIntervalNotificationTrigger(timeInterval: max(1, segundos), repeats: false))
        UNUserNotificationCenter.current().add(r)
    }

    private static func pendientes() -> [Rato] {
        guard let d = Almacen.defaults.data(forKey: clavePendientes),
              let r = try? JSONDecoder().decode([Rato].self, from: d) else { return [] }
        return r
    }

    private static func guardaPendientes(_ r: [Rato]) {
        if let d = try? JSONEncoder().encode(Array(r.suffix(200))) { Almacen.defaults.set(d, forKey: clavePendientes) }
    }

    /// Manda los ratos que faltan. El servidor no duplica (la clave es el inicio), así que reintentar es seguro.
    static func sincroniza() async {
        let p = pendientes()
        guard !p.isEmpty else { return }
        let sesiones: [[String: Any]] = p.map { ["inicio": $0.inicio, "fin": $0.fin, "intentos": $0.intentos, "apps": $0.apps ?? [:]] }
        guard (try? await API.datos("/api/ladrillo", metodo: "POST", json: ["sesiones": sesiones])) != nil else { return }
        guardaPendientes(pendientes().filter { !p.contains($0) })
    }

    static func texto(_ segundos: Int) -> String {
        let m = segundos / 60
        if m < 60 { return "\(m) min" }
        return m % 60 == 0 ? "\(m / 60) h" : "\(m / 60) h \(m % 60) min"
    }
}

enum AccionLadrillo: String, AppEnum {
    case alternar, activar, desactivar

    static var typeDisplayRepresentation: TypeDisplayRepresentation = "Acción"
    static var caseDisplayRepresentations: [AccionLadrillo: DisplayRepresentation] = [
        .alternar: "Alternar", .activar: "Poner", .desactivar: "Quitar",
    ]
}

/// La acción de Atajos para la pegatina NFC. No abre Tom. Es LiveActivityIntent para poder poner la isla desde Atajos.
struct LadrilloIntent: LiveActivityIntent {
    static var title: LocalizedStringResource = "Ladrillo"
    static var description = IntentDescription("Para la automatización «Al escanear la etiqueta NFC»: pone o quita el modo Ladrillo. Devuelve Sí si queda puesto; úsalo en un «Si» para activar o desactivar el modo de concentración y los filtros de color.")
    static var openAppWhenRun = false

    @Parameter(title: "Acción", default: .alternar)
    var accion: AccionLadrillo

    static var parameterSummary: some ParameterSummary { Summary("\(\.$accion) el ladrillo") }

    func perform() async throws -> some IntentResult & ReturnsValue<Bool> {
        let poner = accion == .activar || (accion == .alternar && !Ladrillo.activo)
        if poner {
            Ladrillo.activa()
            await MainActor.run { Isla.ladrillo() }
            return .result(value: true)
        }
        Ladrillo.desactiva()
        await Ladrillo.sincroniza()
        return .result(value: false)
    }
}

/// Lo que sale en vez del freno de siempre si abres una app frenada con el ladrillo puesto: no hay «Entrar».
struct PantallaLadrillo: View {
    let app: AppFrenada
    let cerrar: () -> Void

    var body: some View {
        VStack(spacing: 22) {
            Spacer()
            Image(systemName: "lock.fill")
                .font(.system(size: 54, weight: .semibold))
                .foregroundStyle(Tema.acento)
            Text("Ladrillo")
                .font(.largeTitle.bold())
            TimelineView(.periodic(from: .now, by: 30)) { _ in
                Text("Llevas \(Ladrillo.texto(Ladrillo.llevados)) sin distracciones")
                    .font(.title3.weight(.semibold))
            }
            Text("\(app.nombre) está bloqueada. Para salir, acerca el móvil a la pegatina.")
                .font(.callout)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 32)
            if Ladrillo.intentos > 0 {
                Text("Llevas \(Ladrillo.resumenIntentos()).")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 32)
            }
            Spacer()
            Button {
                Haptica.shared.toca("marcar")
                cerrar()
            } label: {
                Text("Vale").frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .foregroundStyle(Tema.acentoTexto)
            .controlSize(.large)
            .padding(.horizontal, 24)
            .padding(.bottom, 24)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Tema.fondo.ignoresSafeArea())
    }
}

/// En Configurar: el estado, la salida de emergencia y cómo se monta.
struct SeccionLadrillo: View {
    @State private var ayuda = false
    @State private var emergencia = false
    @State private var activo = Ladrillo.activo

    var body: some View {
        Section {
            if activo {
                TimelineView(.periodic(from: .now, by: 30)) { _ in
                    LabeledContent("Puesto", value: "\(Ladrillo.texto(Ladrillo.llevados)) · \(Ladrillo.resumenIntentos())")
                }
                Button("Quitar sin la pegatina…", role: .destructive) { emergencia = true }
                    .confirmationDialog("¿Quitar el ladrillo sin la pegatina?", isPresented: $emergencia, titleVisibility: .visible) {
                        Button("Quitar", role: .destructive) {
                            Ladrillo.desactiva()
                            activo = false
                            Task { await Ladrillo.sincroniza() }
                        }
                    } message: {
                        Text("Es la salida de emergencia. Lo normal es volver a la pegatina.")
                    }
            } else {
                Text("Quitado. Acerca el móvil a la pegatina para ponerlo.").foregroundStyle(.secondary)
            }
            DisclosureGroup("Cómo se monta", isExpanded: $ayuda) {
                Text("""
                1. Ajustes → Concentración → +: crea uno llamado «Ladrillo». En «Personalizar pantallas» elige una página de inicio solo con lo esencial (Teléfono, Mensajes, Mapas, Tom) y, en Notificaciones, deja solo a quien quieras.
                2. Atajos → Automatización → + → NFC → escanea la pegatina, marca «Ejecutar inmediatamente».
                3. Añade «Ladrillo» de Tom (Alternar).
                4. Añade «Si» con el resultado: si es Sí → «Activar o desactivar modo de concentración» (Ladrillo, activar) y «Establecer filtros de color» (activar); si no → lo mismo, desactivando.
                Para el blanco y negro: Ajustes → Accesibilidad → Pantalla y tamaño del texto → Filtros de color → Escala de grises (déjalo apagado; el atajo lo enciende).

                Con el ladrillo puesto, las apps vigiladas (las que tienen su automatización «Abrir app», en Configurar → Uso de apps) no se abren: sale esta pantalla sin «Entrar». Para que bloquee algo, la app tiene que tener esa automatización.
                """)
                .font(.callout)
                .foregroundStyle(.secondary)
            }
        } header: {
            Text("Ladrillo")
        } footer: {
            Text("Cada rato (cuánto duró y cuántas veces intentaste abrir algo) va al servidor.")
        }
        .onAppear { activo = Ladrillo.activo }
    }
}
