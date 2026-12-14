import SwiftUI

/// Un widget del hub pintado con su gráfica: cifra, línea, barras, anillo, calor o lista (como static/hub.html).
struct WidgetHubVista: View {
    let hub: HubDatos
    let widget: WidgetHub
    let alto: CGFloat

    private var info: DatoCatalogo { hub.info(widget.dato) }
    private var serie: SerieDato? { hub.series[widget.dato] }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline) {
                Text(info.n).font(Hub.letra(12.5, relativo: .caption)).foregroundStyle(Hub.suave).lineLimit(1)
                Spacer(minLength: 6)
                if info.tipo != "reparto" {
                    Text(HubDatos.nombrePeriodo(widget.periodo)).font(Hub.letra(12.5, relativo: .caption)).foregroundStyle(Hub.suave).lineLimit(1)
                }
            }
            contenido
        }
        .padding(Hub.relleno)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Hub.widget, in: RoundedRectangle(cornerRadius: Hub.radioWidget, style: .continuous))
        .clipShape(RoundedRectangle(cornerRadius: Hub.radioWidget, style: .continuous))
        .accessibilityLabel("\(info.n): \(hub.texto(widget.dato, hub.valor(widget))) \(hub.unidad(widget.dato))")
    }

    @ViewBuilder private var contenido: some View {
        switch widget.grafica {
        case "lista": lista
        case "anillo": anillo
        case "calor": calor
        case "linea", "barras": grafica
        default: cifraGrande
        }
    }

    private func cifra(_ tam: CGFloat) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Text(hub.texto(widget.dato, hub.valor(widget)))
                .font(Hub.letraCifra(tam))
                .foregroundStyle(Hub.texto)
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
                if widget.grafica == "linea" {
                    LineaHub(valores: ps)
                        .stroke(Hub.musgo, style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
                } else {
                    BarrasHub(valores: ps)
                }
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
                    .stroke(Hub.musgo, style: StrokeStyle(lineWidth: 9, lineCap: .round))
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
        let v = Array((serie?.v ?? []).suffix(widget.periodo == "anio" ? 364 : widget.periodo == "mes" ? 35 : 7))
        let maximo = max(1, v.compactMap { $0 }.max() ?? 1)
        let semanas = max(1, Int((Double(v.count) / 7).rounded(.up)))
        return GeometryReader { geo in
            let lado = max(2, min((geo.size.width - CGFloat(semanas - 1) * 2) / CGFloat(semanas), (geo.size.height - 12) / 7))
            HStack(alignment: .top, spacing: 2) {
                ForEach(0..<semanas, id: \.self) { s in
                    VStack(spacing: 2) {
                        ForEach(0..<7, id: \.self) { d in
                            let i = s * 7 + d
                            let x = i < v.count ? (v[i] ?? 0) : 0
                            RoundedRectangle(cornerRadius: 2)
                                .fill(x > 0 ? Hub.musgo.opacity(0.3 + 0.7 * min(1, x / maximo)) : Hub.linea)
                                .frame(width: lado, height: lado)
                        }
                    }
                }
            }
        }
    }

    private var lista: some View {
        let partes = serie?.partes ?? []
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

/// Crear o cambiar un widget: sección, dato, gráfica (las que admite el dato) y periodo.
struct CreadorWidget: View {
    let hub: HubDatos
    let original: WidgetHub?
    let guardar: (WidgetHub) -> Void
    let quitar: () -> Void
    @Environment(\.dismiss) private var cerrar
    @State private var seccion: String
    @State private var dato: String
    @State private var grafica: String
    @State private var periodo: String

    init(hub: HubDatos, original: WidgetHub?, guardar: @escaping (WidgetHub) -> Void, quitar: @escaping () -> Void) {
        self.hub = hub
        self.original = original
        self.guardar = guardar
        self.quitar = quitar
        let base = original?.dato ?? hub.catalogo.first?.id ?? "salud.pasos"
        _seccion = State(initialValue: hub.info(base).sec)
        _dato = State(initialValue: base)
        _grafica = State(initialValue: original?.grafica ?? hub.info(base).graficas.first ?? "cifra")
        _periodo = State(initialValue: original?.periodo ?? "semana")
    }

    private var secciones: [String] {
        var vistas: [String] = []
        for c in hub.catalogo where !vistas.contains(c.sec) { vistas.append(c.sec) }
        return vistas
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Qué enseña") {
                    Picker("Sección", selection: $seccion) {
                        ForEach(secciones, id: \.self) { Text($0).tag($0) }
                    }
                    Picker("Dato", selection: $dato) {
                        ForEach(hub.catalogo.filter { $0.sec == seccion }) { Text($0.n).tag($0.id) }
                    }
                }
                Section("Cómo") {
                    Picker("Gráfica", selection: $grafica) {
                        ForEach(HubDatos.graficas.filter { hub.info(dato).graficas.contains($0.id) }) { Text($0.n).tag($0.id) }
                    }
                    if hub.info(dato).tipo != "reparto" {
                        Picker("Periodo", selection: $periodo) {
                            ForEach(HubDatos.periodos) { Text($0.n).tag($0.id) }
                        }
                        .pickerStyle(.segmented)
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
                        var w = original ?? WidgetHub(id: UUID().uuidString, dato: dato, grafica: grafica, periodo: periodo, x: 0, y: 0, w: 4, h: 3)
                        w.dato = dato
                        w.grafica = grafica
                        w.periodo = periodo
                        guardar(w)
                        cerrar()
                    }
                }
            }
            .onChange(of: seccion) { _, s in
                if hub.info(dato).sec != s, let primero = hub.catalogo.first(where: { $0.sec == s }) { dato = primero.id }
            }
            .onChange(of: dato) { _, d in
                let gs = hub.info(d).graficas
                if !gs.contains(grafica) { grafica = gs.first ?? "cifra" }
            }
        }
        .presentationDetents([.medium, .large])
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
                        Navegador.shared.abre(info.ruta)
                    } label: {
                        Text("Abrir \(info.sec)")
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
