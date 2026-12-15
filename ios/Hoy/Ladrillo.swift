import SwiftUI
import AppIntents

/// Ladrillo: el modo «brick phone» con una pegatina NFC (la de Yago se llama «fstvl-b»).
/// Automatización de Atajos «Al escanear la etiqueta NFC» → acción «Ladrillo» de Tom (alterna). Mientras está puesto,
/// el Freno no deja entrar en ninguna app frenada (sin pase, sin espera, sin aperturas libres): solo se quita volviendo a
/// la pegatina (o, en Configurar, con la salida de emergencia). La acción devuelve Sí/No para que el mismo atajo ponga o
/// quite un modo de concentración «Ladrillo» y los filtros de color (blanco y negro).
/// Cada rato (de poner a quitar, con las aperturas que se toparon con él) va al servidor: POST /api/ladrillo.
enum Ladrillo {
    private static let claveInicio = "ladrillo.inicio"
    private static let claveIntentos = "ladrillo.intentos"
    private static let clavePendientes = "ladrillo.pendientes"

    struct Rato: Codable, Equatable {
        let inicio: Int
        let fin: Int
        let intentos: Int
    }

    static var inicio: Date? {
        let t = Almacen.defaults.double(forKey: claveInicio)
        return t > 0 ? Date(timeIntervalSince1970: t) : nil
    }
    static var activo: Bool { inicio != nil }
    static var intentos: Int { Almacen.defaults.integer(forKey: claveIntentos) }
    static var llevados: Int { inicio.map { max(0, Int(Date().timeIntervalSince($0))) } ?? 0 }

    static func activa() {
        guard !activo else { return }
        Almacen.defaults.set(Date().timeIntervalSince1970, forKey: claveInicio)
        Almacen.defaults.set(0, forKey: claveIntentos)
    }

    /// Quita el ladrillo y deja el rato pendiente de mandar (menos de un minuto es un toque sin querer: no cuenta).
    @discardableResult
    static func desactiva() -> Rato? {
        guard let ini = inicio else { return nil }
        let rato = Rato(inicio: Int(ini.timeIntervalSince1970), fin: Int(Date().timeIntervalSince1970), intentos: intentos)
        Almacen.defaults.removeObject(forKey: claveInicio)
        Almacen.defaults.set(0, forKey: claveIntentos)
        if rato.fin - rato.inicio >= 60 { guardaPendientes(pendientes() + [rato]) }
        return rato
    }

    /// Una app frenada se ha topado con el ladrillo.
    static func apuntaIntento() { Almacen.defaults.set(intentos + 1, forKey: claveIntentos) }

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
        let sesiones = p.map { ["inicio": $0.inicio, "fin": $0.fin, "intentos": $0.intentos] }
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

/// La acción de Atajos para la pegatina NFC. No abre Tom.
struct LadrilloIntent: AppIntent {
    static var title: LocalizedStringResource = "Ladrillo"
    static var description = IntentDescription("Para la automatización «Al escanear la etiqueta NFC»: pone o quita el modo Ladrillo. Devuelve Sí si queda puesto; úsalo en un «Si» para activar o desactivar el modo de concentración y los filtros de color.")
    static var openAppWhenRun = false

    @Parameter(title: "Acción", default: .alternar)
    var accion: AccionLadrillo

    static var parameterSummary: some ParameterSummary { Summary("\(\.$accion) el ladrillo") }

    func perform() async throws -> some IntentResult & ReturnsValue<Bool> & ProvidesDialog {
        let poner = accion == .activar || (accion == .alternar && !Ladrillo.activo)
        if poner {
            Ladrillo.activa()
            return .result(value: true, dialog: "Ladrillo puesto")
        }
        let rato = Ladrillo.desactiva()
        await Ladrillo.sincroniza()
        let texto = rato.map { "Ladrillo fuera: \(Ladrillo.texto($0.fin - $0.inicio))" } ?? "No había ladrillo"
        return .result(value: false, dialog: "\(texto)")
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
            if Ladrillo.intentos > 1 {
                Text("Es la vez \(Ladrillo.intentos) que lo intentas.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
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
                    LabeledContent("Puesto", value: "\(Ladrillo.texto(Ladrillo.llevados)) · \(Ladrillo.intentos) intentos")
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

                Con el ladrillo puesto, las apps frenadas (las que tienen su automatización «Frenar app») no se abren: sale esta pantalla sin «Entrar». Para que bloquee algo, la app tiene que estar frenada.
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
