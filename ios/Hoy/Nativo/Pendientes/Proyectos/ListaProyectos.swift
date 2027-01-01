import SwiftUI

/// La pestaña «Proyectos» de Pendientes: los proyectos por horizonte (Ahora, Este mes, Futuro) con su anillo. Tocar uno
/// lo abre a pantalla completa (ProyectoVista). Arriba, «Nuevo proyecto» y la hoja de ruta de todos.
struct ListaProyectosVista: View {
    @State private var datos = DatosProyectos.shared
    @State private var abierto: IdProyecto?
    @State private var creando = false
    @State private var viendoRuta = false
    @ObservedObject private var navegador = Navegador.shared

    struct IdProyecto: Identifiable { let id: String }

    var body: some View {
        List {
            Section {
                HStack(spacing: Tema.Espacio.s) {
                    boton("Nuevo proyecto", icono: "plus", principal: true) { creando = true }
                    if !datos.lista.isEmpty {
                        boton("Hoja de ruta", icono: "calendar.day.timeline.left", principal: false) { viendoRuta = true }
                    }
                    Spacer()
                }
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets())
            }
            ForEach(Horizonte.todos, id: \.self) { h in
                let ps = datos.de(h)
                if !ps.isEmpty {
                    Section {
                        ForEach(ps) { p in fila(p) }
                    } header: {
                        Text(Horizonte.nombre(h))
                            .font(Tema.fuente(.pequeno, peso: .semibold)).foregroundStyle(Tema.suave)
                            .textCase(nil)
                    }
                    .listRowBackground(Tema.carta)
                }
            }
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .listSectionSpacing(Tema.Espacio.m)
        .contentMargins(.bottom, 110, for: .scrollContent)   // el hueco de la barra
        .refreshable { await datos.carga() }
        .overlay { vacio }
        .task { await datos.carga() }
        // «/proyectos.html?p=Nombre» (Navegador): ese proyecto, a pantalla completa
        .onChange(of: navegador.abreProyecto, initial: true) { _, pedido in
            guard let pedido else { return }
            navegador.abreProyecto = nil
            if !pedido.isEmpty { abierto = IdProyecto(id: pedido) }
        }
        .tostada(abierto == nil ? datos.aviso : nil) { datos.aviso = nil }
        .fullScreenCover(item: $abierto, onDismiss: { Task { await datos.carga() } }) { x in
            ProyectoVista(id: x.id)
        }
        .sheet(isPresented: $creando) {
            HojaNuevoProyecto { p in abierto = IdProyecto(id: p.id) }
        }
        .sheet(isPresented: $viendoRuta) {
            RutaProyectosVista { id in
                viendoRuta = false
                Task {
                    try? await Task.sleep(for: .milliseconds(350))
                    abierto = IdProyecto(id: id)
                }
            }
        }
    }

    private func boton(_ texto: String, icono: String, principal: Bool, accion: @escaping () -> Void) -> some View {
        Button(action: accion) {
            Label(texto, systemImage: icono)
                .font(Tema.fuente(.pequeno, peso: .semibold))
                .foregroundStyle(principal ? Tema.acentoTexto : Tema.texto)
                .padding(.horizontal, 14).padding(.vertical, 9)
                .background(principal ? Tema.acento : Tema.carta2, in: Capsule())
        }
        .buttonStyle(.plain)
    }

    private func fila(_ p: Proyecto) -> some View {
        Button {
            Haptica.shared.toca(.marcar)
            abierto = IdProyecto(id: p.id)
        } label: {
            HStack(spacing: Tema.Espacio.m) {
                if p.horizonte == "futuro" {
                    Color.clear.frame(width: 26, height: 26)
                } else {
                    AnilloProyecto(pct: p.pct, tam: 26, vacio: p.sinEmpezar || p.total == 0)
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(p.nombre)
                        .font(Tema.fuente(.destacado, peso: p.horizonte == "futuro" ? .regular : .semibold))
                        .foregroundStyle(p.horizonte == "futuro" ? Tema.suave : Tema.texto)
                        .lineLimit(1)
                    let l = lineaProyecto(p)
                    if !l.isEmpty {
                        Text(l).font(Tema.fuente(.pequeno)).foregroundStyle(Tema.suave).lineLimit(1)
                    }
                }
                Spacer(minLength: Tema.Espacio.s)
                if p.sinEmpezar && p.horizonte == "mes" {
                    Text("Empezar").font(Tema.fuente(.pequeno, peso: .semibold)).foregroundStyle(Tema.texto)
                } else if p.horizonte != "futuro" && p.total > 0 {
                    Text("\(p.pct) %").font(Tema.fuente(.pequeno)).foregroundStyle(Tema.suave).monospacedDigit()
                }
            }
            .padding(.vertical, 4)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityHint("Abre el proyecto")
    }

    @ViewBuilder private var vacio: some View {
        if datos.lista.isEmpty && datos.cargado {
            VStack(spacing: Tema.Espacio.s) {
                Image(systemName: "square.stack.3d.up").font(.system(size: 34)).foregroundStyle(Tema.tenue)
                Text("Todavía no hay proyectos. Crea uno con su nombre, su horizonte y, si quieres, unas notas: Claude no entra hasta que lo empiezas.")
                    .font(Tema.fuente(.texto)).foregroundStyle(Tema.suave)
                    .multilineTextAlignment(.center)
            }
            .padding(Tema.Espacio.xl)
            .allowsHitTesting(false)
        } else if !datos.cargado, let e = datos.error {
            Text(e).font(Tema.fuente(.pequeno)).foregroundStyle(Tema.peligro).padding(Tema.Espacio.xl)
        }
    }
}

/// Proyecto nuevo: nombre, horizonte, fecha límite (si tiene) y notas.
struct HojaNuevoProyecto: View {
    var alCrear: (Proyecto) -> Void
    @Environment(\.dismiss) private var cierra
    @State private var datos = DatosProyectos.shared
    @State private var nombre = ""
    @State private var horizonte = "mes"
    @State private var conLimite = false
    @State private var limite = Date()
    @State private var notas = ""
    @State private var creando = false
    @FocusState private var enNombre: Bool

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Nombre", text: $nombre).focused($enNombre).submitLabel(.done)
                    Picker("Horizonte", selection: $horizonte) {
                        ForEach(Horizonte.todos, id: \.self) { Text(Horizonte.nombre($0)).tag($0) }
                    }
                    .pickerStyle(.segmented)
                }
                .listRowBackground(Tema.carta)
                Section {
                    Toggle("Fecha límite", isOn: $conLimite.animation())
                    if conLimite {
                        DatePicker("Día", selection: $limite, displayedComponents: .date)
                    }
                }
                .listRowBackground(Tema.carta)
                Section {
                    TextField("Lo que tengas en la cabeza: para qué, ideas, enlaces…", text: $notas, axis: .vertical)
                        .lineLimit(3...10)
                } header: {
                    Text("Notas").textCase(nil)
                } footer: {
                    Text("Claude no entra hasta que lo empiezas: entonces te propone las tareas.")
                }
                .listRowBackground(Tema.carta)
            }
            .scrollContentBackground(.hidden)
            .background(Tema.fondo)
            .navigationTitle("Proyecto nuevo")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancelar") { cierra() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Crear") {
                        creando = true
                        Task {
                            let p = await datos.crea(nombre: nombre.trimmingCharacters(in: .whitespacesAndNewlines), horizonte: horizonte,
                                                     limite: conLimite ? Fecha.dia(limite) : nil, notas: notas)
                            creando = false
                            if let p {
                                cierra()
                                try? await Task.sleep(for: .milliseconds(350))
                                alCrear(p)
                            }
                        }
                    }
                    .disabled(nombre.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || creando)
                }
            }
            .tostada(datos.aviso) { datos.aviso = nil }
        }
        .onAppear { enNombre = true }
        .presentationDetents([.large])
    }
}

/// La hoja de ruta de todos, en el móvil: una agenda con los hitos y las fechas límite por orden.
struct RutaProyectosVista: View {
    var alAbrir: (String) -> Void
    @Environment(\.dismiss) private var cierra
    @State private var datos = DatosProyectos.shared

    private struct Cosa: Identifiable {
        let id = UUID()
        var dia: String
        var t: String
        var proyecto: Proyecto
        var limite: Bool
    }

    private var cosas: [Cosa] {
        var out: [Cosa] = []
        for p in datos.lista {
            for h in p.hitos where !h.dia.isEmpty && !h.hecho { out.append(Cosa(dia: h.dia, t: h.t, proyecto: p, limite: false)) }
            if !p.limite.isEmpty { out.append(Cosa(dia: p.limite, t: "Fecha límite", proyecto: p, limite: true)) }
        }
        return out.sorted { $0.dia < $1.dia }
    }

    private func mes(_ dia: String) -> String {
        guard let f = FechasES.fecha(dia) else { return dia }
        let m = FechasES.texto(f, "LLLL").capitalized
        return dia.prefix(4) == Fecha.hoy().prefix(4) ? m : "\(m) \(dia.prefix(4))"
    }

    var body: some View {
        NavigationStack {
            List {
                let cs = cosas
                let meses = cs.reduce(into: [String]()) { r, c in if r.last != String(c.dia.prefix(7)) { r.append(String(c.dia.prefix(7))) } }
                if cs.isEmpty {
                    Text("Cuando pongas hitos con fecha o fechas límite, salen aquí por orden.")
                        .font(Tema.fuente(.texto)).foregroundStyle(Tema.suave)
                        .listRowBackground(Tema.carta)
                }
                ForEach(meses, id: \.self) { m in
                    Section {
                        ForEach(cs.filter { $0.dia.hasPrefix(m) }) { c in
                            Button { alAbrir(c.proyecto.id) } label: { fila(c) }
                                .buttonStyle(.plain)
                        }
                    } header: {
                        Text(mes(m + "-01")).font(Tema.fuente(.pequeno, peso: .semibold)).foregroundStyle(Tema.suave).textCase(nil)
                    }
                    .listRowBackground(Tema.carta)
                }
                let sin = datos.lista.filter { p in p.limite.isEmpty && !p.hitos.contains { !$0.dia.isEmpty && !$0.hecho } }
                if !sin.isEmpty {
                    Section {
                        Text(sin.map(\.nombre).joined(separator: ", ")).font(Tema.fuente(.texto)).foregroundStyle(Tema.suave)
                    } header: {
                        Text("Sin fechas").font(Tema.fuente(.pequeno, peso: .semibold)).foregroundStyle(Tema.suave).textCase(nil)
                    }
                    .listRowBackground(Tema.carta)
                }
            }
            .listStyle(.insetGrouped)
            .scrollContentBackground(.hidden)
            .background(Tema.fondo)
            .navigationTitle("Hoja de ruta")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Listo") { cierra() } } }
        }
    }

    private func fila(_ c: Cosa) -> some View {
        let pasada = c.dia < Fecha.hoy()
        return HStack(alignment: .top, spacing: Tema.Espacio.m) {
            Text(FechasES.corta(c.dia))
                .font(Tema.fuente(.pequeno)).foregroundStyle(Tema.suave).monospacedDigit()
                .frame(width: 54, alignment: .leading)
            Group {
                if c.limite { BanderaLimite() } else { RomboHito(hecho: false) }
            }
            .padding(.top, 2)
            VStack(alignment: .leading, spacing: 2) {
                Text(c.t).font(Tema.fuente(.destacado, peso: .semibold)).foregroundStyle(Tema.texto)
                Text(c.limite && c.proyecto.total > 0 ? "\(c.proyecto.nombre) · \(c.proyecto.pct) %" : c.proyecto.nombre)
                    .font(Tema.fuente(.pequeno)).foregroundStyle(Tema.suave)
            }
            Spacer(minLength: 0)
        }
        .opacity(pasada ? 0.55 : 1)
        .contentShape(Rectangle())
    }
}
