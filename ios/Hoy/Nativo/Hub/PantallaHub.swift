import SwiftUI

/// El hub del rediseño (fase 1, docs/rediseno.md): cabecera, el escenario (de momento solo el cielo según la hora; el
/// mundo 3D con el zorro llega en la fase 2) y la rejilla de widgets de cuatro columnas, S (media fila) y M (fila
/// entera). Mantener pulsado un widget entra en edición: se arrastran para recolocarlos, cambian de tamaño y se quitan.
/// Se enciende en Configurar → «Hoy nuevo»; mientras tanto la portada sigue siendo PantallaHoy.
struct PantallaHub: View {
    @State private var datos = DatosNativos.shared
    @State private var piezas = HubDisposicion.lee()
    @State private var editando = false
    @Environment(\.accessibilityReduceMotion) private var quieto

    private var visibles: [HubPieza] { piezas.filter { !($0.oculto ?? false) } }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Hub.hueco + 6) {
                cabecera
                HubEscenario()
                rejilla
                if editando { anadir }
            }
            .padding(.horizontal, Hub.margen)
            .padding(.bottom, 120)
        }
        .scrollIndicators(.hidden)
        .background(Hub.pantalla.ignoresSafeArea())
        .refreshable { await datos.recarga() }
        .task { await datos.carga() }
        .onChange(of: piezas) { _, nuevas in HubDisposicion.guarda(nuevas) }
    }

    // MARK: cabecera

    private var cabecera: some View {
        HStack(alignment: .lastTextBaseline) {
            VStack(alignment: .leading, spacing: 2) {
                Text(Self.saludo())
                    .font(Hub.letraCifra(34))
                    .foregroundStyle(Hub.texto)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                Text(Self.fecha())
                    .font(Hub.letra(13, relativo: .footnote))
                    .foregroundStyle(Hub.suave)
            }
            Spacer(minLength: 8)
            if editando {
                Button("Listo") { withAnimation(.snappy) { editando = false } }
                    .font(Hub.letra(15, peso: .semibold))
                    .foregroundStyle(Hub.texto)
                    .padding(.horizontal, 16)
                    .frame(minHeight: 44)
                    .background(Hub.widget, in: Capsule())
            } else {
                Button {
                    Navegador.shared.abre("/ajustes.html")
                } label: {
                    Image(systemName: "slider.horizontal.3")
                        .font(.system(size: 16, weight: .medium))
                        .foregroundStyle(Hub.suave)
                        .frame(width: 44, height: 44)
                        .background(Hub.widget, in: Circle())
                }
                .accessibilityLabel("Ajustes")
            }
        }
        .padding(.top, 8)
    }

    static func saludo(_ fecha: Date = Date()) -> String {
        let h = Calendar.current.component(.hour, from: fecha)
        return h < 6 ? "Buenas noches" : h < 13 ? "Buenos días" : h < 21 ? "Buenas tardes" : "Buenas noches"
    }

    static func fecha(_ fecha: Date = Date()) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "es_ES")
        f.dateFormat = "EEEE d 'de' MMMM"
        return f.string(from: fecha)
    }

    // MARK: rejilla

    private var rejilla: some View {
        VStack(spacing: Hub.hueco) {
            ForEach(HubDisposicion.filas(visibles), id: \.self) { fila in
                HStack(spacing: Hub.hueco) {
                    ForEach(fila) { p in celda(p) }
                    if fila.count == 1 && !fila[0].grande { Color.clear.frame(maxWidth: .infinity) }
                }
                .fixedSize(horizontal: false, vertical: true)
            }
        }
        .animation(quieto ? nil : .snappy(duration: 0.35), value: piezas)
    }

    private func celda(_ p: HubPieza) -> some View {
        HubWidget(id: p.id, datos: datos, editando: editando)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .overlay(alignment: .topLeading) { if editando { botonQuitar(p) } }
            .overlay(alignment: .bottomTrailing) { if editando { botonTamano(p) } }
            .modifier(Tiembla(activo: editando && !quieto))
            .simultaneousGesture(LongPressGesture(minimumDuration: 0.45).onEnded { _ in
                guard !editando else { return }
                Haptica.shared.toca(.marcar)
                withAnimation(.snappy) { editando = true }
            })
            .modifier(Arrastrable(id: p.id, activo: editando))
            .dropDestination(for: String.self) { ids, _ in
                guard editando, let de = ids.first else { return false }
                mueve(de, a: p.id)
                return true
            }
    }

    private func botonQuitar(_ p: HubPieza) -> some View {
        Button {
            cambia(p.id) { $0.oculto = true }
        } label: {
            Image(systemName: "minus.circle.fill")
                .symbolRenderingMode(.palette)
                .foregroundStyle(Color.white, Hub.suave)
                .font(.system(size: 22))
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .offset(x: -14, y: -14)
        .accessibilityLabel("Quitar \(HubDisposicion.nombre(p.id))")
    }

    private func botonTamano(_ p: HubPieza) -> some View {
        Button {
            cambia(p.id) { $0.grande.toggle() }
        } label: {
            Image(systemName: p.grande ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Hub.texto)
                .frame(width: 30, height: 30)
                .background(Hub.pantalla, in: Circle())
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .accessibilityLabel(p.grande ? "Hacer pequeño \(HubDisposicion.nombre(p.id))" : "Hacer grande \(HubDisposicion.nombre(p.id))")
    }

    @ViewBuilder private var anadir: some View {
        let ocultos = piezas.filter { $0.oculto ?? false }
        if !ocultos.isEmpty {
            Menu {
                ForEach(ocultos) { p in
                    Button(HubDisposicion.nombre(p.id)) { cambia(p.id) { $0.oculto = nil } }
                }
            } label: {
                Label("Añadir widget", systemImage: "plus")
                    .font(Hub.letra(15, peso: .medium))
                    .foregroundStyle(Hub.texto)
                    .frame(maxWidth: .infinity, minHeight: 48)
                    .background(Hub.widget, in: RoundedRectangle(cornerRadius: Hub.radioWidget, style: .continuous))
            }
        }
    }

    private func cambia(_ id: String, _ cambio: (inout HubPieza) -> Void) {
        guard let i = piezas.firstIndex(where: { $0.id == id }) else { return }
        var p = piezas[i]
        cambio(&p)
        withAnimation(.snappy) { piezas[i] = p }
    }

    private func mueve(_ de: String, a destino: String) {
        guard de != destino, let i = piezas.firstIndex(where: { $0.id == de }), let j = piezas.firstIndex(where: { $0.id == destino }) else { return }
        withAnimation(.snappy) {
            let p = piezas.remove(at: i)
            piezas.insert(p, at: j)
        }
    }
}

/// En edición, los widgets tiemblan como en la pantalla de inicio del iPhone (no con «reducir movimiento»).
private struct Tiembla: ViewModifier {
    let activo: Bool
    @ViewBuilder func body(content: Content) -> some View {
        if activo {
            content.phaseAnimator([-1.1, 1.1]) { vista, giro in
                vista.rotationEffect(.degrees(giro))
            } animation: { _ in .easeInOut(duration: 0.13) }
        } else {
            content
        }
    }
}

/// Solo en edición se pueden arrastrar (fuera de ella, el toque abre la sección).
private struct Arrastrable: ViewModifier {
    let id: String
    let activo: Bool
    @ViewBuilder func body(content: Content) -> some View {
        if activo { content.draggable(id) } else { content }
    }
}

/// La portada: el hub nuevo si está encendido en Configurar («Hoy nuevo»); si no, la Hoy de siempre.
struct PortadaHoy: View {
    @AppStorage("hubNuevo", store: Almacen.defaults) private var nuevo = false
    var body: some View {
        if nuevo { PantallaHub() } else { PantallaHoy() }
    }
}

/// El escenario de Hoy. En la fase 1, solo el cielo según la hora real (Tierra rica); en la fase 2, el mundo 3D.
struct HubEscenario: View {
    var body: some View {
        TimelineView(.everyMinute) { contexto in
            let h = Calendar.current.component(.hour, from: contexto.date)
            let cielo = Self.cielo(h)
            RoundedRectangle(cornerRadius: Hub.radioEscena, style: .continuous)
                .fill(LinearGradient(colors: [cielo.0, cielo.1], startPoint: .top, endPoint: .bottom))
                .frame(height: 270)
                .overlay(alignment: .bottom) {
                    Text("Aquí vivirá tu mundo, con el zorro")
                        .font(Hub.letra(12, relativo: .caption))
                        .foregroundStyle(Self.esDia(h) ? Color(hex: "#6F6F6B") : Color.white.opacity(0.7))
                        .padding(.bottom, 12)
                }
        }
        .accessibilityHidden(true)
    }

    static func esDia(_ h: Int) -> Bool { h >= 8 && h < 18 }

    static func cielo(_ h: Int) -> (Color, Color) {
        if esDia(h) { return (Color(hex: "#E3CFA9"), Color(hex: "#F5ECDB")) }
        if (h >= 18 && h < 21) || (h >= 6 && h < 8) { return (Color(hex: "#3D3660"), Color(hex: "#EE9478")) }
        return (Color(hex: "#0B1020"), Color(hex: "#1B2236"))
    }
}

/// Al pulsar un widget se hunde un poco.
private struct HubPulsar: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.985 : 1)
            .animation(.snappy(duration: 0.25), value: configuration.isPressed)
    }
}

/// Cada widget: su etiqueta, su cifra y lo que la acompaña. Tocarlo abre su sección.
struct HubWidget: View {
    let id: String
    let datos: DatosNativos
    let editando: Bool

    private var hoy: Hoy? { datos.hoy }

    var body: some View {
        Button {
            guard !editando else { return }
            Navegador.shared.abre(Self.destino(id))
        } label: {
            contenido
                .frame(maxWidth: .infinity, minHeight: Hub.altoWidget - 2 * Hub.relleno, maxHeight: .infinity, alignment: .topLeading)
                .padding(Hub.relleno)
                .background(Hub.widget, in: RoundedRectangle(cornerRadius: Hub.radioWidget, style: .continuous))
                .contentShape(RoundedRectangle(cornerRadius: Hub.radioWidget, style: .continuous))
        }
        .buttonStyle(HubPulsar())
    }

    static func destino(_ id: String) -> String {
        switch id {
        case "habitos", "racha": return "/habitos.html"
        case "gastos": return "/gastos.html"
        case "pendientes": return "/pendientes.html"
        case "entreno": return "/entreno.html"
        case "cartera": return "/inversiones.html"
        case "salud": return "/salud.html"
        case "calendario": return "/calendario.html"
        default: return "/"
        }
    }

    @ViewBuilder private var contenido: some View {
        switch id {
        case "habitos": habitos
        case "racha": racha
        case "gastos": gastos
        case "pendientes": pendientes
        case "entreno": entreno
        case "cartera": cartera
        case "salud": salud
        case "calendario": calendario
        default: EmptyView()
        }
    }

    // MARK: piezas comunes

    private func etiqueta(_ t: String, color: Color = Hub.suave) -> some View {
        Text(t).font(Hub.letra(12.5, relativo: .caption)).foregroundStyle(color).lineLimit(1)
    }

    private func cifra(_ valor: String, resto: String? = nil, vivo: Bool = false) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Text(valor)
                .font(Hub.letraCifra())
                .foregroundStyle(vivo ? Hub.musgo : Hub.texto)
                .lineLimit(1)
                .minimumScaleFactor(0.5)
                .contentTransition(.numericText())
            if let resto {
                Text(resto).font(Hub.letra(13, peso: .medium, relativo: .footnote)).foregroundStyle(Hub.suave).lineLimit(1)
            }
        }
    }

    private func barra(_ fraccion: Double, aviso: Bool) -> some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(Hub.linea)
                Capsule().fill(aviso ? Hub.aviso : Hub.texto).frame(width: geo.size.width * min(1, max(0, fraccion)))
            }
        }
        .frame(height: 4)
    }

    // MARK: los widgets

    private var habitos: some View {
        let hs = datos.habitosDeHoy
        let hechos = hs.filter(\.listo).count
        return VStack(alignment: .leading, spacing: 8) {
            etiqueta("Hábitos")
            Spacer(minLength: 0)
            cifra("\(hechos)", resto: "de \(hs.count)")
            HStack(spacing: 5) {
                ForEach(Array(hs.prefix(12).enumerated()), id: \.offset) { _, h in
                    Circle().fill(h.listo ? Hub.musgo : Hub.linea).frame(width: 7, height: 7)
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Hábitos: \(hechos) de \(hs.count)")
    }

    private var racha: some View {
        let mejor = (hoy?.habitos ?? []).max { $0.racha < $1.racha }
        let dias = mejor?.racha ?? 0
        return VStack(alignment: .leading, spacing: 8) {
            etiqueta("Racha")
            Spacer(minLength: 0)
            cifra("\(dias)", resto: dias == 1 ? "día" : "días", vivo: dias > 0)
            etiqueta(dias > 0 ? (mejor?.n ?? "") : "Sin racha todavía")
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Racha: \(dias) días\(dias > 0 ? ", \(mejor?.n ?? "")" : "")")
    }

    private var gastos: some View {
        let g = hoy?.gastos
        let total = g?.total ?? 0
        let presu = g?.presu
        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                etiqueta("Gastado este mes")
                Spacer()
                if let presu { etiqueta("de \(Hub.euros(presu))") }
            }
            Spacer(minLength: 0)
            cifra(Hub.miles(Int(total.rounded())), resto: "€")
            if let presu, presu > 0 { barra(total / presu, aviso: total > presu) }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Gastado este mes: \(Hub.euros(total))\(presu.map { " de \(Hub.euros($0))" } ?? "")")
    }

    private var pendientes: some View {
        let ts = datos.tareasDeHoy
        let dia = hoy?.hoy ?? Fecha.hoy()
        let atrasadas = ts.filter { t in
            guard let d = t.due, !d.isEmpty else { return false }
            return d < dia
        }.count
        return VStack(alignment: .leading, spacing: 8) {
            etiqueta("Pendientes")
            Spacer(minLength: 0)
            cifra("\(ts.count)", resto: "para hoy")
            if atrasadas > 0 {
                etiqueta(atrasadas == 1 ? "1 atrasada" : "\(atrasadas) atrasadas", color: Hub.aviso)
            } else {
                etiqueta("al día")
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Pendientes: \(ts.count) para hoy, \(atrasadas) atrasadas")
    }

    private var entreno: some View {
        let es = hoy?.entreno ?? []
        let hechos = es.filter(\.hecho).count
        let siguiente = es.first { !$0.hecho }
        let nota = siguiente.map { "toca: \($0.n.lowercased())" } ?? (es.isEmpty ? "día de descanso" : "todo hecho")
        return VStack(alignment: .leading, spacing: 8) {
            etiqueta("Entreno")
            Spacer(minLength: 0)
            cifra("\(hechos)", resto: es.isEmpty ? "hoy" : "de \(es.count) hoy", vivo: hechos > 0)
            etiqueta(nota)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Entreno: \(hechos) de \(es.count) hoy, \(nota)")
    }

    private var cartera: some View {
        let inv = DatosInversiones.shared
        let total = inv.inf?.total
        let serie = Array((inv.inf?.serie ?? []).suffix(40).map(\.valor))
        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                etiqueta("Cartera")
                Spacer()
                if let t = total, let r = t.rent { etiqueta(DineroES.pct(r), color: r >= 0 ? Hub.musgo : Hub.aviso) }
            }
            Spacer(minLength: 0)
            cifra(total.map { Hub.miles(Int($0.valor.rounded())) } ?? "—", resto: "€")
            if serie.count > 1 {
                HubLinea(valores: serie)
                    .stroke(Hub.musgo, style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
                    .frame(height: 30)
            }
        }
        .task { if inv.inf == nil { await inv.carga() } }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Cartera: \(total.map { Hub.euros($0.valor) } ?? "sin datos")")
    }

    private var salud: some View {
        let pasos = hoy?.salud?.pasos?.ultimo
        let sueno = hoy?.salud?.sueno?.ultimo
        let nota = sueno.map { "sueño \(Hub.horas($0))" } ?? "sin datos de sueño"
        return VStack(alignment: .leading, spacing: 8) {
            etiqueta("Salud")
            Spacer(minLength: 0)
            cifra(pasos.map { Hub.miles($0) } ?? "—", resto: "pasos")
            etiqueta(nota)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Salud: \(pasos.map { Hub.miles($0) } ?? "sin") pasos, \(nota)")
    }

    private var calendario: some View {
        let cal = DatosCalendario.shared
        let dia = UtilCal.hoy()
        let ahora = Self.horaAhora()
        let evento = cal.visibles
            .filter { $0.dia <= dia && $0.finDia >= dia }
            .first { $0.todoElDia || $0.fin.isEmpty || $0.fin >= ahora }
        let cuando = evento.map { $0.todoElDia ? "hoy · todo el día" : "hoy · \($0.inicio)" } ?? "nada más hoy"
        return VStack(alignment: .leading, spacing: 8) {
            etiqueta("Calendario")
            Spacer(minLength: 0)
            Text(evento?.t ?? "Tarde libre")
                .font(Hub.letra(17, peso: .semibold, relativo: .headline))
                .foregroundStyle(Hub.texto)
                .lineLimit(2)
            etiqueta(cuando)
        }
        .task { await cal.carga(alrededor: dia) }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Calendario: \(evento?.t ?? "nada más hoy"), \(cuando)")
    }

    static func horaAhora() -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "HH:mm"
        return f.string(from: Date())
    }
}

/// La línea de la cartera, escalada al alto del widget.
struct HubLinea: Shape {
    let valores: [Double]
    func path(in rect: CGRect) -> Path {
        var p = Path()
        guard valores.count > 1, let lo = valores.min(), let hi = valores.max() else { return p }
        let rango = max(hi - lo, 0.0001)
        for (i, v) in valores.enumerated() {
            let pt = CGPoint(x: rect.minX + rect.width * CGFloat(i) / CGFloat(valores.count - 1),
                             y: rect.maxY - rect.height * CGFloat((v - lo) / rango))
            if i == 0 { p.move(to: pt) } else { p.addLine(to: pt) }
        }
        return p
    }
}
