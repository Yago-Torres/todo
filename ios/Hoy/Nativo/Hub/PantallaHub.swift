import SwiftUI

/// El hub del rediseño (docs/rediseno.md): Hoy a tu manera. Cabecera, el escenario (de momento el cielo según la hora;
/// el mundo 3D con el zorro llega en la fase 2) y una rejilla fina de 8 columnas con los widgets que crea Yago: un dato
/// de cualquier sección, una gráfica y un periodo (HubDatos, /api/series). Mantener pulsado entra en edición: se mantiene
/// y arrastra un widget para moverlo, la esquina lo ensancha o alarga (los demás se apartan) y tocarlo lo cambia.
/// Mismas reglas que static/hub.html. Es la portada (Configurar → «Hoy nuevo», encendido por defecto); apagado, la portada es PantallaHoy.
struct PantallaHub: View {
    @State private var hub = HubDatos.shared
    @State private var editando = false
    @State private var editado: WidgetHub?
    /// El widget abierto en grande (tocarlo fuera de edición).
    @State private var detalle: WidgetHub?
    @State private var creando = false
    @State private var gesto: Gesto?
    @State private var archipielagoGrande = false
    /// Un widget cogido (para moverlo o ensancharlo): mientras, la pantalla no se desplaza ni pasa de sección.
    @State private var moviendo = false
    @Environment(\.accessibilityReduceMotion) private var quieto

    /// El widget que se está moviendo o ensanchando: cómo estaba al empezar y cuánto se ha desplazado el dedo.
    struct Gesto: Equatable {
        var id: String
        var ensancha: Bool
        var original: WidgetHub
        var desliz: CGSize = .zero
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Hub.hueco + 6) {
                cabecera
                HubEscenario(grande: archipielagoGrande,
                             alTocar: { if !editando { withAnimation(.snappy(duration: 0.45)) { archipielagoGrande = true } } },
                             alCerrar: { withAnimation(.snappy(duration: 0.45)) { archipielagoGrande = false } })
                if hub.widgets.isEmpty {
                    Text("Sin widgets. Mantén pulsado aquí o toca «Añadir».")
                        .font(Hub.letra(14)).foregroundStyle(Hub.suave)
                        .frame(maxWidth: .infinity, minHeight: 120)
                } else {
                    rejilla
                }
            }
            .padding(.horizontal, Hub.margen)
            .padding(.bottom, 120)
        }
        .scrollIndicators(.hidden)
        .scrollDisabled(moviendo)
        .background(Hub.pantalla.ignoresSafeArea())
        .refreshable { await hub.carga() }
        .task { await hub.carga() }
        .onChange(of: hub.series["habitos.dia"]?.ahora, initial: true) { _, dia in animo(dia) }
        // tocar el escenario abre el archipiélago (no en edición)
        .onAppear {
            Mundo.shared.alAbrir = { ruta in
                withAnimation(.snappy) { archipielagoGrande = false }
                Haptica.shared.toca(.marcar)
                Navegador.shared.abre(ruta)
            }
        }
        .onDisappear { if archipielagoGrande { archipielagoGrande = false } }
        .sheet(item: $editado) { w in
            CreadorWidget(hub: hub, original: w) { nuevo in guardaWidget(nuevo) } quitar: { quita(w) }
        }
        .sheet(item: $detalle) { w in DetalleWidget(hub: hub, widget: w) }
        .sheet(isPresented: $creando) {
            CreadorWidget(hub: hub, original: nil) { nuevo in guardaWidget(nuevo) } quitar: {}
        }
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
                Button("Añadir") { creando = true }
                    .buttonStyle(BotonHub(principal: false))
                Button("Listo") { withAnimation(.snappy) { editando = false } }
                    .buttonStyle(BotonHub(principal: true))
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

    // MARK: la rejilla

    private var altoRejilla: CGFloat {
        let filas = hub.widgets.map { $0.y + $0.h }.max() ?? 0
        return max(0, CGFloat(filas) * (Hub.fila + Hub.hueco) - Hub.hueco)
    }

    private var rejilla: some View {
        GeometryReader { geo in
            let celda = (geo.size.width - Hub.hueco * CGFloat(Hub.columnas - 1)) / CGFloat(Hub.columnas)
            ZStack(alignment: .topLeading) {
                ForEach(hub.widgets) { w in
                    pieza(w, celda: celda)
                }
            }
            .frame(width: geo.size.width, height: altoRejilla, alignment: .topLeading)
        }
        .frame(height: altoRejilla)
        .modifier(SoloEnEdicion(activo: editando))
        .animation(quieto ? nil : .snappy(duration: 0.3), value: hub.widgets)
    }

    private func pieza(_ w: WidgetHub, celda: CGFloat) -> some View {
        let ancho = CGFloat(w.w) * celda + CGFloat(w.w - 1) * Hub.hueco
        let alto = CGFloat(w.h) * Hub.fila + CGFloat(w.h - 1) * Hub.hueco
        let activo = gesto?.id == w.id
        let desliz = activo && gesto?.ensancha == false ? (gesto?.desliz ?? .zero) : .zero
        return WidgetHubVista(hub: hub, widget: w, alto: alto)
            .frame(width: ancho, height: alto, alignment: .top)
            .clipped()   // nada se sale de su sitio (una lista larga se montaba sobre los vecinos)
            .overlay(alignment: .bottomTrailing) {
                if editando { asa(w, celda: celda) }
            }
            .modifier(Tiembla(activo: editando && !quieto && !activo))
            .shadow(color: .black.opacity(activo ? 0.18 : 0), radius: 18, y: 10)
            .offset(x: CGFloat(w.x) * (celda + Hub.hueco) + desliz.width, y: CGFloat(w.y) * (Hub.fila + Hub.hueco) + desliz.height)
            .zIndex(activo ? 2 : 0)
            .contentShape(RoundedRectangle(cornerRadius: Hub.radioWidget, style: .continuous))
            .onTapGesture {
                if editando { editado = w } else { detalle = w }
            }
            // mantener pulsado entra en edición (como la pantalla de inicio del iPhone)
            .onLongPressGesture(minimumDuration: 0.4, maximumDistance: 12) {
                guard !editando else { return }
                Haptica.shared.toca(.marcar)
                withAnimation(.snappy) { editando = true }
            }
            .simultaneousGesture(editando ? mover(w, celda: celda) : nil)
            .accessibilityElement(children: .combine)
            .accessibilityAction(named: editando ? "Cambiar" : "Abrir") {
                if editando { editado = w } else { detalle = w }
            }
    }

    /// La esquina para ensanchar y alargar.
    private func asa(_ w: WidgetHub, celda: CGFloat) -> some View {
        Image(systemName: "arrow.up.left.and.arrow.down.right")
            .font(.system(size: 12, weight: .bold))
            .foregroundStyle(Hub.texto)
            .frame(width: 28, height: 28)
            .background(Hub.pantalla, in: Circle())
            .frame(width: 44, height: 44)
            .contentShape(Rectangle())
            .highPriorityGesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { v in
                        if gesto == nil { gesto = Gesto(id: w.id, ensancha: true, original: w); moviendo = true }
                        guard let g = gesto else { return }
                        var n = g.original
                        n.w = max(2, min(Hub.columnas - n.x, g.original.w + Int((v.translation.width / (celda + Hub.hueco)).rounded())))
                        n.h = max(2, min(10, g.original.h + Int((v.translation.height / (Hub.fila + Hub.hueco)).rounded())))
                        aplica(n)
                    }
                    .onEnded { _ in termina() }
            )
            .accessibilityHidden(true)
    }

    /// Mantener y arrastrar: el widget sigue al dedo y encaja en la rejilla; los demás se apartan.
    private func mover(_ w: WidgetHub, celda: CGFloat) -> some Gesture {
        LongPressGesture(minimumDuration: 0.2)
            .sequenced(before: DragGesture(minimumDistance: 0))
            .onChanged { valor in
                // ya mantenido: se coge (la pantalla deja de desplazarse) aunque el dedo aún no se mueva
                guard case .second(true, let quizas) = valor else { return }
                if !moviendo { moviendo = true }
                guard let arrastre = quizas else { return }
                if gesto == nil { gesto = Gesto(id: w.id, ensancha: false, original: w); Haptica.shared.toca(.marcar) }
                guard var g = gesto, !g.ensancha else { return }
                var n = g.original
                let dx = Int((arrastre.translation.width / (celda + Hub.hueco)).rounded())
                let dy = Int((arrastre.translation.height / (Hub.fila + Hub.hueco)).rounded())
                n.x = max(0, min(Hub.columnas - n.w, g.original.x + dx))
                n.y = max(0, g.original.y + dy)
                g.desliz = CGSize(width: arrastre.translation.width - CGFloat(n.x - g.original.x) * (celda + Hub.hueco),
                                  height: arrastre.translation.height - CGFloat(n.y - g.original.y) * (Hub.fila + Hub.hueco))
                gesto = g
                aplica(n)
            }
            .onEnded { _ in termina() }
    }

    private func aplica(_ n: WidgetHub) {
        var ws = hub.widgets
        guard let i = ws.firstIndex(where: { $0.id == n.id }) else { return }
        if ws[i] == n && gesto?.ensancha == true { return }
        ws[i] = n
        hub.widgets = HubDatos.asienta(ws, fijo: n.id)
    }

    private func termina() {
        let id = gesto?.id
        withAnimation(.snappy) {
            gesto = nil
            hub.widgets = HubDatos.asienta(hub.widgets, fijo: id)
        }
        moviendo = false
        hub.guarda()
    }

    private func guardaWidget(_ w: WidgetHub) {
        var ws = hub.widgets
        if let i = ws.firstIndex(where: { $0.id == w.id }) {
            ws[i] = w
        } else {
            var nuevo = w
            nuevo.y = ws.map { $0.y + $0.h }.max() ?? 0
            ws.append(nuevo)
        }
        hub.widgets = HubDatos.asienta(ws, fijo: nil)
        hub.guarda()
        Task { await hub.trae() }
    }

    /// El ánimo del zorro sale del día: contento con todo hecho; cansado si a las 21:00 no llegas a la mitad.
    private func animo(_ dia: Double?) {
        let h = Calendar.current.component(.hour, from: Date())
        let hecho = dia ?? 0
        Mundo.shared.estado(["alegre": hecho >= 100, "fallo": h >= 21 && dia != nil && hecho < 50 ? 0.6 : 0])
    }

    private func quita(_ w: WidgetHub) {
        hub.widgets = HubDatos.asienta(hub.widgets.filter { $0.id != w.id }, fijo: nil)
        hub.guarda()
    }
}

/// En edición, la rejilla es una zona sin deslizar de sección (Pestanas): arrastrar ahí mueve los widgets.
private struct SoloEnEdicion: ViewModifier {
    let activo: Bool
    @ViewBuilder func body(content: Content) -> some View {
        if activo { content.sinDeslizarSeccion() } else { content }
    }
}

/// En edición, los widgets tiemblan como en la pantalla de inicio del iPhone (no con «reducir movimiento»).
private struct Tiembla: ViewModifier {
    let activo: Bool
    @ViewBuilder func body(content: Content) -> some View {
        if activo {
            content.phaseAnimator([-0.7, 0.7]) { vista, giro in
                vista.rotationEffect(.degrees(giro))
            } animation: { _ in .easeInOut(duration: 0.13) }
        } else {
            content
        }
    }
}

private struct BotonHub: ButtonStyle {
    let principal: Bool
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(Hub.letra(15, peso: .semibold))
            .foregroundStyle(principal ? Hub.pantalla : Hub.texto)
            .padding(.horizontal, 16)
            .frame(minHeight: 44)
            .background(principal ? Hub.texto : Hub.widget, in: Capsule())
            .opacity(configuration.isPressed ? 0.8 : 1)
    }
}

/// La portada: el hub nuevo si está encendido en Configurar («Hoy nuevo»); si no, la Hoy de siempre.
struct PortadaHoy: View {
    @AppStorage("hubPortada", store: Almacen.defaults) private var nuevo = true
    var body: some View {
        if nuevo { PantallaHub() } else { PantallaHoy() }
    }
}
