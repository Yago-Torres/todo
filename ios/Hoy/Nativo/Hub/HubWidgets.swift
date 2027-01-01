import SwiftUI

/// Un widget del hub pintado con su gráfica: cifra, línea, barras, anillo, calor o lista (como static/hub.html).
struct WidgetHubVista: View {
    let hub: HubDatos
    let widget: WidgetHub
    let alto: CGFloat

    private var info: DatoCatalogo { hub.info(widget.dato) }
    private var serie: SerieDato? { hub.series[widget.dato] }
    private var acento: Color { Hub.acento(widget.color) }
    private var titulo: String {
        if let t = widget.titulo, !t.isEmpty { return t }
        if widget.grafica == "proyecto", serie?.proyecto?.horizonte == "mes" { return "Proyecto de este mes" }
        return info.n
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline) {
                Text(titulo).font(Hub.letra(12.5, relativo: .caption)).foregroundStyle(Hub.suave).lineLimit(1)
                Spacer(minLength: 6)
                if info.tipo != "reparto" {
                    Text(HubDatos.nombrePeriodo(widget.periodo)).font(Hub.letra(12.5, relativo: .caption)).foregroundStyle(Hub.suave).lineLimit(1)
                } else if widget.grafica == "proyecto", let p = serie?.proyecto, (p.total ?? 0) > 0 {
                    Text("\(p.pct ?? 0) %").font(Hub.letra(12.5, relativo: .caption)).foregroundStyle(Hub.suave).monospacedDigit()
                }
            }
            contenido
        }
        .padding(Hub.relleno)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Hub.widget, in: RoundedRectangle(cornerRadius: Hub.radioWidget, style: .continuous))
        .clipShape(RoundedRectangle(cornerRadius: Hub.radioWidget, style: .continuous))
        .accessibilityLabel("\(titulo): \(hub.texto(widget.dato, hub.valor(widget))) \(hub.unidad(widget.dato))")
    }

    @ViewBuilder private var contenido: some View {
        switch widget.grafica {
        case "lista": lista
        case "proyecto": proyecto
        case "anillo": anillo
        case "calor": calor
        case "linea", "area", "puntos", "barras": grafica
        default: cifraGrande
        }
    }

    private func cifra(_ tam: CGFloat) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Text(hub.texto(widget.dato, hub.valor(widget)))
                .font(Hub.letraCifra(tam))
                .foregroundStyle(widget.color == nil ? Hub.texto : acento)
                .lineLimit(1)
                .minimumScaleFactor(0.5)
                .contentTransition(.numericText())
            Text(hub.unidad(widget.dato)).font(Hub.letra(13, peso: .medium, relativo: .footnote)).foregroundStyle(Hub.suave).lineLimit(1)
        }
    }

    /// La cifra crece con el alto del widget.
    private var tamCifra: CGFloat { min(64, max(26, alto * 0.34)) }

    private var cifraGrande: some View {
        let s = serie
        let esGasto = widget.dato == "gastos.dia"
        let meta: Double? = {
            guard let m = s?.meta else { return nil }
            return (widget.periodo == "hoy" || info.agg != "suma" || info.tipo == "reparto" || esGasto) ? m : nil
        }()
        let usa = esGasto ? s?.ahora : hub.valor(widget)
        return VStack(alignment: .leading, spacing: 6) {
            Spacer(minLength: 0)
            cifra(tamCifra)
            if esGasto, let m = meta {
                Text("\(Hub.miles(s?.ahora ?? 0)) € de \(Hub.miles(m)) € este ciclo")
                    .font(Hub.letra(12.5, relativo: .caption)).foregroundStyle(Hub.suave).lineLimit(1)
            } else if let a = s?.atrasadas, a > 0 {
                Text(a == 1 ? "1 atrasada" : "\(a) atrasadas").font(Hub.letra(12.5, relativo: .caption)).foregroundStyle(Hub.aviso)
            }
            if let m = meta, m > 0 {
                BarraHub(fraccion: (usa ?? 0) / m, aviso: (usa ?? 0) > m)
            }
        }
    }

    private var grafica: some View {
        let ps = hub.puntos(widget)
        let hay = ps.contains { $0 != nil }
        return VStack(alignment: .leading, spacing: 6) {
            cifra(min(34, max(20, alto * 0.22)))
            if hay {
                GraficaHub(valores: ps, tipo: widget.grafica, color: acento, suave: widget.suave ?? false, grosor: widget.grosor ?? "media",
                           objetivo: widget.objetivo, media: widget.media ?? false)
            } else {
                Text("sin datos en \(HubDatos.nombrePeriodo(widget.periodo))").font(Hub.letra(12.5, relativo: .caption)).foregroundStyle(Hub.suave)
                Spacer(minLength: 0)
            }
        }
    }

    private var anillo: some View {
        let s = serie
        let ps = hub.puntos(widget)
        let v = hub.valor(widget)
        let fraccion: Double = {
            if info.tipo == "reparto" { return (s?.meta ?? 0) > 0 ? (s?.ahora ?? 0) / (s?.meta ?? 1) : 0 }
            if widget.dato.hasPrefix("habito.") { return ps.isEmpty ? 0 : Double(ps.filter { ($0 ?? 0) > 0 }.count) / Double(ps.count) }
            guard let m = s?.meta, m > 0 else { return 0 }
            let total = info.agg == "suma" && widget.periodo != "hoy" ? m * Double(max(1, ps.count)) : m
            return (v ?? 0) / total
        }()
        return HStack(spacing: 12) {
            ZStack {
                Circle().stroke(Hub.linea, lineWidth: 9)
                Circle().trim(from: 0, to: max(0, min(1, fraccion)))
                    .stroke(acento, style: StrokeStyle(lineWidth: 9, lineCap: .round))
                    .rotationEffect(.degrees(-90))
            }
            .padding(4)
            .aspectRatio(1, contentMode: .fit)
            .frame(maxHeight: 120)
            cifra(min(34, max(20, alto * 0.22)))
            Spacer(minLength: 0)
        }
        .frame(maxHeight: .infinity)
    }

    private var calor: some View {
        CalorHub(serie: serie, periodo: widget.periodo, color: acento, alto: alto)
    }

    /// «Proyecto de ahora» (01/01/2027, como static/hub.html): su anillo, el nombre, el siguiente paso y lo próximo con fecha.
    private var proyecto: some View {
        let p = serie?.proyecto
        let fraccion = Double(p?.hechas ?? 0) / Double(max(1, p?.total ?? 0))
        return HStack(spacing: 14) {
            if p != nil {
                ZStack {
                    Circle().stroke(Hub.linea, lineWidth: 7)
                    Circle().trim(from: 0, to: max(0, min(1, fraccion)))
                        .stroke(acento, style: StrokeStyle(lineWidth: 7, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                }
                .padding(3.5)
                .frame(width: min(64, max(36, alto - 2 * Hub.relleno - 30)), height: min(64, max(36, alto - 2 * Hub.relleno - 30)))
            }
            VStack(alignment: .leading, spacing: 3) {
                Text(p?.nombre ?? "Nada en Ahora").font(Hub.letra(16, peso: .semibold, relativo: .headline)).foregroundStyle(Hub.texto).lineLimit(1)
                Text(Self.pasoProyecto(p)).font(Hub.letra(13.5, relativo: .subheadline))
                    .foregroundStyle(p == nil ? Hub.suave : Hub.texto).lineLimit(p == nil ? 2 : 1)
                if let l = Self.luegoProyecto(p) {
                    HStack(spacing: 6) {
                        if p?.hito != nil {
                            RoundedRectangle(cornerRadius: 1).stroke(Hub.suave, lineWidth: 1.5)
                                .frame(width: 7, height: 7).rotationEffect(.degrees(45))
                        }
                        Text(l).font(Hub.letra(12.5, relativo: .caption)).foregroundStyle(Hub.suave).lineLimit(1)
                    }
                }
            }
            Spacer(minLength: 0)
        }
        .frame(maxHeight: .infinity)
    }

    static func pasoProyecto(_ p: ProyectoSerie?) -> String {
        guard let p else { return "Elige uno en Proyectos y sale aquí con su siguiente paso." }
        if (p.empezado ?? "").isEmpty { return "Sin empezar: Claude te propone las tareas al empezarlo" }
        if let s = p.siguiente, !s.isEmpty { return "Siguiente: \(s)" }
        return (p.total ?? 0) > 0 ? "Todo hecho" : "Sin tareas todavía"
    }

    /// El próximo hito (con su día) o, si no hay, la fecha límite.
    static func luegoProyecto(_ p: ProyectoSerie?) -> String? {
        guard let p else { return nil }
        if let h = p.hito {
            if let d = h.dia, !d.isEmpty { return "\(h.t) · \(FechasES.corta(d))" }
            return h.t
        }
        if let l = p.limite, !l.isEmpty { return "Fecha límite · \(FechasES.corta(l))" }
        return nil
    }

    private var lista: some View {
        // solo las filas que caben: una lista más larga que el widget lo hacía crecer y montarse sobre los de al lado
        let caben = max(1, Int((alto - 2 * Hub.relleno - 26) / 23))
        let partes = Array((serie?.partes ?? []).prefix(caben))
        return VStack(alignment: .leading, spacing: 5) {
            if partes.isEmpty {
                Text("Nada por aquí").font(Hub.letra(12.5, relativo: .caption)).foregroundStyle(Hub.suave)
            }
            ForEach(Array(partes.enumerated()), id: \.offset) { _, p in
                HStack(spacing: 8) {
                    Text(p.n).font(Hub.letra(13.5, relativo: .subheadline)).foregroundStyle(Hub.texto).lineLimit(1)
                    Spacer(minLength: 4)
                    Text(Self.lado(p)).font(Hub.letra(12, relativo: .caption)).foregroundStyle(Hub.suave).monospacedDigit().lineLimit(1)
                }
            }
            Spacer(minLength: 0)
        }
    }

    /// Lo que va a la derecha de cada fila: el importe, o la fecha («14/12 10:00»).
    static func lado(_ p: ParteSerie) -> String {
        if let v = p.v { return "\(Hub.miles(v)) €" }
        guard let d = p.d, d.count >= 10 else { return "" }
        let dia = "\(d.dropFirst(8).prefix(2))/\(d.dropFirst(5).prefix(2))"
        if let h = p.h, !h.isEmpty { return "\(dia) \(h)" }
        return dia
    }
}

struct BarraHub: View {
    let fraccion: Double
    let aviso: Bool
    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(Hub.linea)
                Capsule().fill(aviso ? Hub.aviso : Hub.texto).frame(width: geo.size.width * min(1, max(0, fraccion)))
            }
        }
        .frame(height: 4)
    }
}

/// La línea de una serie, escalada a su caja (los días sin dato se saltan).
struct LineaHub: Shape {
    let valores: [Double?]
    func path(in rect: CGRect) -> Path {
        var p = Path()
        let hay = valores.compactMap { $0 }
        guard valores.count > 1, let lo = hay.min(), let hi = hay.max() else { return p }
        let rango = max(hi - lo, 0.0001)
        var empezado = false
        for (i, v) in valores.enumerated() {
            guard let v else { continue }
            let pt = CGPoint(x: rect.minX + rect.width * CGFloat(i) / CGFloat(valores.count - 1),
                             y: rect.maxY - rect.height * CGFloat((v - lo) / rango))
            if empezado { p.addLine(to: pt) } else { p.move(to: pt); empezado = true }
        }
        return p
    }
}

/// Barras de una serie; la última (hoy, o esta semana) en musgo.
struct BarrasHub: View {
    let valores: [Double?]
    var body: some View {
        GeometryReader { geo in
            let hi = max(0.0001, valores.compactMap { $0 }.max() ?? 1)
            let paso = geo.size.width / CGFloat(max(1, valores.count))
            ZStack(alignment: .bottomLeading) {
                ForEach(Array(valores.enumerated()), id: \.offset) { i, v in
                    let alto = geo.size.height * CGFloat((v ?? 0) / hi)
                    RoundedRectangle(cornerRadius: 1.5)
                        .fill(i == valores.count - 1 ? Hub.musgo : Hub.texto)
                        .frame(width: max(1, paso * 0.7), height: max(0, alto))
                        .offset(x: CGFloat(i) * paso + paso * 0.15)
                }
            }
            .frame(width: geo.size.width, height: geo.size.height, alignment: .bottomLeading)
        }
    }
}

/// Crear o cambiar un widget a tu manera: qué dato, cómo se ve (gráfica, estilo, color, nombre) y sus líneas de referencia
/// (tu objetivo y tu media). Arriba, la vista previa con los datos de verdad, que cambia mientras eliges.
struct CreadorWidget: View {
    let hub: HubDatos
    let original: WidgetHub?
    let guardar: (WidgetHub) -> Void
    let quitar: () -> Void
    @Environment(\.dismiss) private var cerrar
    @State private var seccion: String
    @State private var b: WidgetHub          // el borrador: lo que se ve en la vista previa y lo que se guarda
    @State private var objetivoTexto: String

    init(hub: HubDatos, original: WidgetHub?, guardar: @escaping (WidgetHub) -> Void, quitar: @escaping () -> Void) {
        self.hub = hub
        self.original = original
        self.guardar = guardar
        self.quitar = quitar
        let base = original?.dato ?? hub.catalogo.first?.id ?? "salud.pasos"
        let w = original ?? WidgetHub(id: UUID().uuidString, dato: base, grafica: hub.info(base).graficas.first ?? "cifra", periodo: "semana",
                                      x: 0, y: 0, w: 4, h: 3)
        _seccion = State(initialValue: hub.info(base).sec)
        _b = State(initialValue: w)
        _objetivoTexto = State(initialValue: w.objetivo.map { Self.textoObjetivo($0, unidad: hub.info(base).u) } ?? "")
    }

    private var secciones: [String] {
        var vistas: [String] = []
        for c in hub.catalogo where !vistas.contains(c.sec) { vistas.append(c.sec) }
        return vistas
    }

    private var info: DatoCatalogo { hub.info(b.dato) }
    private var esSerie: Bool { HubDatos.deSerie.contains(b.grafica) }
    /// El sueño va en minutos, pero el objetivo se escribe en horas.
    private var unidadObjetivo: String { info.u == "min" ? "horas" : info.u }

    static func textoObjetivo(_ v: Double, unidad: String) -> String {
        let x = unidad == "min" ? v / 60 : v
        return x == x.rounded() ? String(Int(x)) : Hub.coma(x, 1)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    WidgetHubVista(hub: hub, widget: b, alto: 170)
                        .frame(height: 170)
                        .listRowInsets(EdgeInsets())
                        .listRowBackground(Color.clear)
                        .accessibilityLabel("Vista previa")
                }
                Section("Qué enseña") {
                    Picker("Sección", selection: $seccion) {
                        ForEach(secciones, id: \.self) { Text($0).tag($0) }
                    }
                    Picker("Dato", selection: $b.dato) {
                        ForEach(hub.catalogo.filter { $0.sec == seccion }) { Text($0.n).tag($0.id) }
                    }
                    TextField("Nombre (si no, \(info.n))", text: Binding(get: { b.titulo ?? "" }, set: { b.titulo = $0.isEmpty ? nil : $0 }))
                }
                Section("Cómo se ve") {
                    Picker("Gráfica", selection: $b.grafica) {
                        ForEach(hub.graficasDe(b.dato)) { Text($0.n).tag($0.id) }
                    }
                    if info.tipo != "reparto" {
                        Picker("Periodo", selection: $b.periodo) {
                            ForEach(HubDatos.periodos) { Text($0.n).tag($0.id) }
                        }
                        .pickerStyle(.segmented)
                    }
                    if ["linea", "area", "puntos"].contains(b.grafica) {
                        Toggle("Línea suave", isOn: Binding(get: { b.suave ?? false }, set: { b.suave = $0 ? true : nil }))
                    }
                    if b.grafica == "barras" {
                        Picker("Barras", selection: Binding(get: { b.grosor ?? "media" }, set: { b.grosor = $0 == "media" ? nil : $0 })) {
                            ForEach(HubDatos.grosores) { Text($0.n).tag($0.id) }
                        }
                        .pickerStyle(.segmented)
                    }
                    Picker("Color", selection: Binding(get: { b.color ?? "" }, set: { b.color = $0.isEmpty ? nil : $0 })) {
                        ForEach(HubDatos.colores) { c in
                            Label { Text(c.n) } icon: { Image(systemName: "circle.fill").foregroundStyle(Hub.acento(c.id.isEmpty ? nil : c.id)) }
                                .tag(c.id)
                        }
                    }
                }
                if esSerie {
                    Section {
                        HStack {
                            Text("Tu objetivo")
                            Spacer()
                            TextField("ninguno", text: $objetivoTexto)
                                .keyboardType(.decimalPad)
                                .multilineTextAlignment(.trailing)
                                .frame(maxWidth: 110)
                            Text(unidadObjetivo).foregroundStyle(.secondary)
                        }
                        Toggle("Línea de tu media", isOn: Binding(get: { b.media ?? false }, set: { b.media = $0 ? true : nil }))
                    } header: {
                        Text("Líneas de referencia")
                    } footer: {
                        Text("El objetivo es una línea fija (8 horas de sueño, 10.000 pasos…); la media, la del periodo que ves.")
                    }
                }
                if original != nil {
                    Section {
                        Button("Quitar este widget", role: .destructive) { quitar(); cerrar() }
                    }
                }
            }
            .navigationTitle(original == nil ? "Nuevo widget" : "Cambiar widget")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancelar") { cerrar() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(original == nil ? "Añadir" : "Guardar") {
                        guardar(b)
                        cerrar()
                    }
                }
            }
            .onChange(of: seccion) { _, s in
                if hub.info(b.dato).sec != s, let primero = hub.catalogo.first(where: { $0.sec == s }) { b.dato = primero.id }
            }
            .onChange(of: b.dato) { _, d in
                let gs = hub.graficasDe(d).map(\.id)
                if !gs.contains(b.grafica) { b.grafica = gs.first ?? "cifra" }
                b.objetivo = nil
                objetivoTexto = ""
            }
            .onChange(of: objetivoTexto) { _, texto in
                let n = Double(texto.replacingOccurrences(of: ",", with: ".").trimmingCharacters(in: .whitespaces))
                b.objetivo = n.map { info.u == "min" ? $0 * 60 : $0 }
            }
            .task(id: b.dato) { await hub.traeDato(b.dato) }   // la vista previa, con los datos de verdad
        }
        .presentationDetents([.large])
    }
}

/// Un widget en grande: su gráfica con el periodo a elegir (semana, mes, año), el resumen (total, media, máximo, mínimo)
/// y un botón a su sección. Se abre al tocar un widget del hub fuera de edición.
struct DetalleWidget: View {
    let hub: HubDatos
    @State private var w: WidgetHub
    @Environment(\.dismiss) private var cerrar

    init(hub: HubDatos, widget: WidgetHub) {
        self.hub = hub
        var g = widget
        if g.periodo == "hoy" { g.periodo = "semana" }
        // en grande, la historia: las cifras y los anillos se ven como barras (si el dato lo admite)
        if ["cifra", "anillo"].contains(g.grafica), hub.info(g.dato).graficas.contains("barras") { g.grafica = "barras" }
        _w = State(initialValue: g)
    }

    private var info: DatoCatalogo { hub.info(w.dato) }
    /// La casilla del proyecto de ahora abre ese proyecto (Navegador: /proyectos.html?p=…), no la lista.
    private var proyectoAbierto: ProyectoSerie? { w.dato == "proyectos.ahora" ? hub.series[w.dato]?.proyecto : nil }
    private var rutaAbrir: String {
        guard let p = proyectoAbierto else { return info.ruta }
        return "/proyectos.html?p=" + (p.id.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? p.id)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    if info.tipo != "reparto" {
                        Picker("Periodo", selection: $w.periodo) {
                            ForEach(HubDatos.periodos.filter { $0.id != "hoy" }) { Text($0.n).tag($0.id) }
                        }
                        .pickerStyle(.segmented)
                    }
                    WidgetHubVista(hub: hub, widget: w, alto: 320)
                        .frame(height: 320)
                    if info.tipo != "reparto" { resumen }
                    Button {
                        cerrar()
                        Navegador.shared.abre(rutaAbrir)
                    } label: {
                        Text(proyectoAbierto != nil ? "Abrir el proyecto" : "Abrir \(info.sec)")
                            .font(Hub.letra(16, peso: .semibold))
                            .foregroundStyle(Hub.pantalla)
                            .frame(maxWidth: .infinity, minHeight: 50)
                            .background(Hub.texto, in: Capsule())
                    }
                }
                .padding(Hub.margen)
            }
            .background(Hub.pantalla.ignoresSafeArea())
            .navigationTitle(info.n)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Listo") { cerrar() } } }
        }
        .presentationDetents([.large])
    }

    private var resumen: some View {
        let xs = hub.puntos(w).compactMap { $0 }
        let filas: [(String, Double?)] = [
            ("Total", xs.isEmpty || info.agg != "suma" ? nil : xs.reduce(0, +)),
            ("Media", xs.isEmpty ? nil : xs.reduce(0, +) / Double(xs.count)),
            ("Máximo", xs.max()),
            ("Mínimo", xs.min()),
        ]
        return LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: Hub.hueco) {
            ForEach(Array(filas.filter { $0.1 != nil }.enumerated()), id: \.offset) { _, fila in
                VStack(alignment: .leading, spacing: 4) {
                    Text(fila.0).font(Hub.letra(12.5, relativo: .caption)).foregroundStyle(Hub.suave)
                    HStack(alignment: .firstTextBaseline, spacing: 5) {
                        Text(hub.texto(w.dato, fila.1)).font(Hub.letraCifra(30)).foregroundStyle(Hub.texto)
                        Text(hub.unidad(w.dato)).font(Hub.letra(12, peso: .medium, relativo: .caption)).foregroundStyle(Hub.suave)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(Hub.relleno)
                .background(Hub.widget, in: RoundedRectangle(cornerRadius: Hub.radioWidget, style: .continuous))
                .accessibilityElement(children: .combine)
            }
        }
    }
}


/// La gráfica de una serie a tu manera: línea (recta o suave), área, puntos o barras (finas, medias o gruesas), en su
/// color, con la línea de tu objetivo y la de tu media si las pides. Los días sin dato se saltan.
struct GraficaHub: View {
    let valores: [Double?]
    let tipo: String
    let color: Color
    let suave: Bool
    let grosor: String
    let objetivo: Double?
    let media: Bool

    var body: some View {
        GeometryReader { geo in
            let hay = valores.compactMap { $0 }
            let mediaV: Double? = media && !hay.isEmpty ? hay.reduce(0, +) / Double(hay.count) : nil
            let refs = [objetivo, mediaV].compactMap { $0 }
            let barras = tipo == "barras"
            let lo = barras ? 0 : (hay + refs).min() ?? 0
            let hi = max(lo + 0.0001, ((hay + refs).max() ?? 1) * (barras ? 1.05 : 1))
            let y = { (v: Double) -> CGFloat in geo.size.height - geo.size.height * CGFloat((v - lo) / (hi - lo)) }
            let x = { (i: Int) -> CGFloat in valores.count < 2 ? geo.size.width / 2 : geo.size.width * CGFloat(i) / CGFloat(valores.count - 1) }
            let pts: [CGPoint] = valores.enumerated().compactMap { i, v in v.map { CGPoint(x: x(i), y: y($0)) } }
            ZStack(alignment: .topLeading) {
                if barras {
                    let paso = geo.size.width / CGFloat(max(1, valores.count))
                    let ancho = paso * (grosor == "fina" ? 0.32 : grosor == "gruesa" ? 0.86 : 0.6)
                    ForEach(Array(valores.enumerated()), id: \.offset) { i, v in
                        let alto = geo.size.height - y(v ?? 0)
                        RoundedRectangle(cornerRadius: min(3, ancho / 2))
                            .fill(color.opacity(i == valores.count - 1 ? 1 : 0.55))
                            .frame(width: max(1, ancho), height: max(0, alto))
                            .offset(x: CGFloat(i) * paso + (paso - ancho) / 2, y: geo.size.height - max(0, alto))
                    }
                } else {
                    if tipo == "area", let primero = pts.first, let ultimo = pts.last {
                        Self.camino(pts, suave: suave, cierre: (ultimo.x, primero.x, geo.size.height))
                            .fill(color.opacity(0.18))
                    }
                    if tipo != "puntos" {
                        Self.camino(pts, suave: suave, cierre: nil)
                            .stroke(color, style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
                    }
                    if tipo == "puntos" || valores.count <= 31 {
                        ForEach(Array(pts.enumerated()), id: \.offset) { _, p in
                            Circle().fill(color).frame(width: tipo == "puntos" ? 7 : 4, height: tipo == "puntos" ? 7 : 4)
                                .position(p)
                        }
                    }
                }
                if let o = objetivo { referencia(y(o), "objetivo", ancho: geo.size.width, punteada: false) }
                if let m = mediaV { referencia(y(m), "media", ancho: geo.size.width, punteada: true) }
            }
        }
    }

    private func referencia(_ y: CGFloat, _ nombre: String, ancho: CGFloat, punteada: Bool) -> some View {
        ZStack(alignment: .topTrailing) {
            Path { p in p.move(to: CGPoint(x: 0, y: y)); p.addLine(to: CGPoint(x: ancho, y: y)) }
                .stroke(Hub.suave, style: StrokeStyle(lineWidth: 1, dash: punteada ? [2, 3] : [6, 4]))
            Text(nombre).font(Hub.letra(10, relativo: .caption2)).foregroundStyle(Hub.suave)
                .offset(y: max(0, y - 14))
        }
        .frame(width: ancho, alignment: .topTrailing)
    }

    /// El trazo por los puntos: rectas, o una curva suave (Catmull-Rom); con `cierre` baja hasta el suelo (el área).
    static func camino(_ pts: [CGPoint], suave: Bool, cierre: (CGFloat, CGFloat, CGFloat)?) -> Path {
        var p = Path()
        guard let primero = pts.first else { return p }
        p.move(to: primero)
        for i in 1..<max(1, pts.count) {
            let b = pts[i]
            if suave {
                let a = pts[i - 1], antes = pts[max(0, i - 2)], despues = pts[min(pts.count - 1, i + 1)]
                let c1 = CGPoint(x: a.x + (b.x - antes.x) / 6, y: a.y + (b.y - antes.y) / 6)
                let c2 = CGPoint(x: b.x - (despues.x - a.x) / 6, y: b.y - (despues.y - a.y) / 6)
                p.addCurve(to: b, control1: c1, control2: c2)
            } else {
                p.addLine(to: b)
            }
        }
        if let c = cierre {
            p.addLine(to: CGPoint(x: c.0, y: c.2))
            p.addLine(to: CGPoint(x: c.1, y: c.2))
            p.closeSubpath()
        }
        return p
    }
}


/// El calendario de calor, como en la web (static/hub.html, calor()): llena su widget. 7 y 30 días, un calendario
/// (columnas de lunes a domingo, una fila por semana, con el número del día si cabe); un año, como GitHub (una columna
/// por semana, filas de lunes a domingo). Hecho en su color, en claro lo que no tocaba, en gris lo que faltó; hoy con
/// borde; muy tenue, antes de que existiera el hábito.
struct CalorHub: View {
    let serie: SerieDato?
    let periodo: String
    let color: Color
    let alto: CGFloat

    private static let dias = ["L", "M", "X", "J", "V", "S", "D"]
    private static let meses = ["ene", "feb", "mar", "abr", "may", "jun", "jul", "ago", "sep", "oct", "nov", "dic"]

    private struct Casilla { let fila: Int; let col: Int; let v: Double; let libre: Bool; let antes: Bool; let hoy: Bool; let fecha: Date }

    var body: some View {
        let n = periodo == "anio" ? 365 : periodo == "mes" ? 30 : 7
        let v = Array((serie?.v ?? []).suffix(n)).map { $0 ?? 0 }
        let lib = Array((serie?.libre ?? []).suffix(n))
        let maximo = max(1, v.max() ?? 1)
        let cal = Calendar(identifier: .gregorian)
        let hoy = cal.startOfDay(for: .now)
        let fecha = { (i: Int) in cal.date(byAdding: .day, value: i - (v.count - 1), to: hoy) ?? hoy }
        let filaDe = { (d: Date) in (cal.component(.weekday, from: d) + 5) % 7 }   // lunes = 0
        let ini = v.isEmpty ? 0 : filaDe(fecha(0))
        let semanas = max(1, (ini + v.count + 6) / 7)
        let primero = v.indices.first { v[$0] > 0 || (lib.indices.contains($0) && lib[$0] == 1) } ?? 0
        let empieza = serie?.libre != nil ? primero : 0
        let casillas: [Casilla] = v.indices.map { i in
            let k = ini + i
            let l = lib.indices.contains(i) && lib[i] == 1
            return Casilla(fila: k % 7, col: k / 7, v: v[i], libre: v[i] == 0 && l, antes: v[i] == 0 && !l && i < empieza,
                           hoy: i == v.count - 1, fecha: fecha(i))
        }
        let anio = periodo == "anio"
        VStack(alignment: .leading, spacing: 6) {
            GeometryReader { geo in
                let cab: CGFloat = 12, hueco: CGFloat = anio ? 2 : 3, izq: CGFloat = anio ? 12 : 0
                let columnas = anio ? semanas : 7, filas = anio ? 7 : semanas
                let ancho = (geo.size.width - izq - CGFloat(columnas - 1) * hueco) / CGFloat(columnas)
                let altoC = (geo.size.height - cab - hueco - CGFloat(filas - 1) * hueco) / CGFloat(filas)
                let conNumero = !anio && altoC >= 15 && ancho >= 18
                ZStack(alignment: .topLeading) {
                    if anio {
                        ForEach([0, 2, 4, 6], id: \.self) { f in
                            let yf: CGFloat = cab + hueco + CGFloat(f) * (altoC + hueco) + altoC / 2
                            Text(Self.dias[f]).font(Hub.letra(9, relativo: .caption2)).foregroundStyle(Hub.suave)
                                .position(x: 4, y: yf)
                        }
                        ForEach(Self.inicioDeMes(casillas, semanas: semanas), id: \.col) { c in
                            let xm: CGFloat = izq + CGFloat(c.col) * (ancho + hueco)
                            Text(Self.meses[cal.component(.month, from: c.fecha) - 1]).font(Hub.letra(9, relativo: .caption2)).foregroundStyle(Hub.suave)
                                .fixedSize()
                                .offset(x: xm)
                        }
                    } else {
                        ForEach(0..<7, id: \.self) { f in
                            let xd: CGFloat = CGFloat(f) * (ancho + hueco)
                            Text(Self.dias[f]).font(Hub.letra(10, relativo: .caption2)).foregroundStyle(Hub.suave)
                                .frame(width: max(1, ancho)).offset(x: xd)
                        }
                    }
                    ForEach(casillas.indices, id: \.self) { i in
                        let c: Casilla = casillas[i]
                        let a: Int = anio ? c.col : c.fila
                        let b: Int = anio ? c.fila : c.col
                        let x: CGFloat = izq + CGFloat(a) * (ancho + hueco)
                        let y: CGFloat = cab + hueco + CGFloat(b) * (altoC + hueco)
                        casillaVista(c, anio: anio, conNumero: conNumero, maximo: maximo)
                            .frame(width: max(1, ancho), height: max(1, altoC))
                            .offset(x: x, y: y)
                    }
                }
            }
            if serie?.libre != nil && alto >= 150 {
                HStack(spacing: 10) {
                    leyenda(color, "hecho"); leyenda(color.opacity(0.25), "no tocaba"); leyenda(Hub.linea, "sin hacer")
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(resumen(casillas))
    }

    private func casillaVista(_ c: Casilla, anio: Bool, conNumero: Bool, maximo: Double) -> some View {
        let radio: CGFloat = anio ? 2 : 4
        let fuerza: Double = 0.35 + 0.65 * min(1, c.v / maximo)
        let fondo: Color = c.v > 0 ? color.opacity(fuerza) : (c.libre ? color.opacity(0.25) : Hub.linea)
        let cal = Calendar(identifier: .gregorian)
        let dia: Int = cal.component(.day, from: c.fecha)
        let mes: String = Self.meses[cal.component(.month, from: c.fecha) - 1]
        let texto: String = dia == 1 ? "1 " + mes : String(dia)
        let lleno: Bool = c.v > 0 && c.v >= maximo
        return RoundedRectangle(cornerRadius: radio, style: .continuous)
            .fill(fondo)
            .opacity(c.antes ? 0.35 : 1)
            .overlay {
                if c.hoy { RoundedRectangle(cornerRadius: radio, style: .continuous).strokeBorder(Hub.texto, lineWidth: 1.5) }
            }
            .overlay(alignment: .topLeading) {
                if conNumero {
                    Text(texto)
                        .font(Hub.letra(10, relativo: .caption2))
                        .foregroundStyle(lleno ? Hub.widget : Hub.suave)
                        .lineLimit(1)
                        .padding(.leading, 4)
                        .padding(.top, 3)
                }
            }
    }

    private func leyenda(_ c: Color, _ t: String) -> some View {
        HStack(spacing: 4) {
            RoundedRectangle(cornerRadius: 2).fill(c).frame(width: 9, height: 9)
            Text(t).font(Hub.letra(11, relativo: .caption2)).foregroundStyle(Hub.suave).lineLimit(1)
        }
    }

    /// Las columnas (lunes) donde empieza un mes: ahí va su nombre, arriba.
    private static func inicioDeMes(_ cs: [Casilla], semanas: Int) -> [Casilla] {
        let cal = Calendar(identifier: .gregorian)
        return cs.filter { c in c.fila == 0 && c.col < semanas - 1 && cal.component(.day, from: c.fecha) <= 7 }
    }

    private func resumen(_ cs: [Casilla]) -> String {
        let hechos = cs.filter { $0.v > 0 }.count, libres = cs.filter(\.libre).count
        return "\(hechos) días hechos de \(cs.count)" + (libres > 0 ? ", \(libres) que no tocaban" : "")
    }
}
