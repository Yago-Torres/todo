import SwiftUI

/// Un proyecto a pantalla completa: su anillo, su nombre y lo que le queda; Tareas (por estado), Ruta (la tira de hitos,
/// los hitos y la fecha límite) y Notas (texto libre). Tocar una tarea abre su hoja (descripción, estimación,
/// subtareas). Sin tareas, ofrece empezarlo con Claude o vacío.
struct ProyectoVista: View {
    let id: String
    enum Vista: Hashable { case tareas, ruta, notas }

    @State private var datos = DatosProyectos.shared
    @Environment(\.dismiss) private var cierra
    @Environment(\.openURL) private var abreURL
    @State private var vista = Vista.tareas
    @State private var elegida: Elegida?
    @State private var empezando = false
    @State private var renombrando = false
    @State private var nombre = ""
    @State private var poniendoLimite = false
    @State private var confirmaArchivar = false
    @State private var hito: HitoEditado?
    @State private var nueva = ""
    @State private var verHechas = false
    @State private var notas = ""
    @FocusState private var enNotas: Bool
    @FocusState private var enNueva: Bool

    struct Elegida: Identifiable { let i: Int; var id: Int { i } }
    struct HitoEditado: Identifiable { let i: Int; var id: Int { i } }   // i == hitos.count: uno nuevo

    private var p: Proyecto? { datos.abierto?.id == id ? datos.abierto : datos.lista.first { $0.id == id } }

    var body: some View {
        ZStack {
            Tema.fondo.ignoresSafeArea()
            if let p {
                ScrollView {
                    VStack(alignment: .leading, spacing: Tema.Espacio.l) {
                        cabecera(p)
                        if p.total == 0 && p.tareas != nil { avisoEmpezar(p) }
                        Picker("Vista", selection: $vista) {
                            Text("Tareas").tag(Vista.tareas)
                            Text("Ruta").tag(Vista.ruta)
                            Text("Notas").tag(Vista.notas)
                        }
                        .pickerStyle(.segmented)
                        switch vista {
                        case .tareas: tareas(p)
                        case .ruta: ruta(p)
                        case .notas: bloqueNotas(p)
                        }
                    }
                    .padding(.horizontal, Tema.Espacio.l)
                    .padding(.top, Tema.Espacio.s)
                    .padding(.bottom, 60)
                }
                .scrollDismissesKeyboard(.interactively)
                .refreshable { await datos.recargaAbierto() }
            } else {
                ProgressView().tint(Tema.suave)
            }
        }
        .task { await datos.abre(id) }
        .onChange(of: datos.abierto?.notas) { _, n in if !enNotas { notas = n ?? "" } }
        .onChange(of: enNotas) { _, dentro in if !dentro { guardaNotas() } }
        .onDisappear { guardaNotas() }
        .tostada(elegida == nil && !empezando ? datos.aviso : nil) { datos.aviso = nil }
        .sheet(item: $elegida) { e in HojaTareaProyecto(indice: e.i) }
        .sheet(isPresented: $empezando) { HojaEmpezar() }
        .sheet(item: $hito) { h in HojaHito(indice: h.i) }
        .sheet(isPresented: $poniendoLimite) { HojaLimite() }
        .alert("Cambiar el nombre", isPresented: $renombrando) {
            TextField("Nombre", text: $nombre)
            Button("Guardar") {
                let n = nombre.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !n.isEmpty, n != p?.nombre else { return }
                Task { await datos.edita(["nombre": n]) }
            }
            Button("Cancelar", role: .cancel) {}
        }
        .confirmationDialog("¿Archivar el proyecto?", isPresented: $confirmaArchivar, titleVisibility: .visible) {
            Button("Archivar", role: .destructive) {
                Task {
                    await datos.archiva()
                    cierra()
                }
            }
        } message: {
            Text("Sale de aquí y de Pendientes, y queda en Archivo/Planificador del vault.")
        }
    }

    // MARK: cabecera

    private func cabecera(_ p: Proyecto) -> some View {
        VStack(alignment: .leading, spacing: Tema.Espacio.m) {
            HStack {
                Button { guardaNotas(); cierra() } label: {
                    Label("Proyectos", systemImage: "chevron.left")
                        .font(Tema.fuente(.pequeno, peso: .medium)).foregroundStyle(Tema.texto)
                        .padding(.horizontal, 12).padding(.vertical, 7)
                        .background(Tema.carta2, in: Capsule())
                }
                .buttonStyle(.plain)
                Spacer()
                if datos.ocupado { ProgressView().tint(Tema.suave) }
                menu(p)
            }
            HStack(spacing: Tema.Espacio.m) {
                AnilloProyecto(pct: p.pct, tam: 58, vacio: p.total == 0, conCifra: true)
                VStack(alignment: .leading, spacing: 3) {
                    Text(p.nombre)
                        .font(Tema.fuente(.titulo)).foregroundStyle(Tema.texto)
                        .onTapGesture { nombre = p.nombre; renombrando = true }
                        .accessibilityAddTraits(.isButton)
                        .accessibilityHint("Toca para cambiar el nombre")
                    Text(metaProyecto(p)).font(Tema.fuente(.pequeno)).foregroundStyle(Tema.suave)
                }
            }
        }
    }

    private func menu(_ p: Proyecto) -> some View {
        Menu {
            Picker("Horizonte", selection: Binding(get: { p.horizonte }, set: { h in Task { await datos.edita(["horizonte": h]) } })) {
                ForEach(Horizonte.todos, id: \.self) { Text(Horizonte.nombre($0)).tag($0) }
            }
            Button { poniendoLimite = true } label: {
                Label(p.limite.isEmpty ? "Poner fecha límite" : "Fecha límite: \(FechasES.corta(p.limite))", systemImage: "flag")
            }
            Button { nombre = p.nombre; renombrando = true } label: { Label("Cambiar el nombre", systemImage: "pencil") }
            if let u = URL(string: p.abrir) {
                Button { abreURL(u) } label: { Label("Abrir en Obsidian", systemImage: "arrow.up.forward.app") }
            }
            Button(role: .destructive) { confirmaArchivar = true } label: { Label("Archivar", systemImage: "archivebox") }
        } label: {
            Image(systemName: "ellipsis")
                .font(.system(size: 16, weight: .semibold)).foregroundStyle(Tema.texto)
                .frame(width: 36, height: 36)
                .background(Tema.carta2, in: Circle())
        }
        .accessibilityLabel("Más opciones del proyecto")
    }

    private func avisoEmpezar(_ p: Proyecto) -> some View {
        VStack(alignment: .leading, spacing: Tema.Espacio.s) {
            Text(p.sinEmpezar ? "Todavía sin empezar" : "Sin tareas todavía")
                .font(Tema.fuente(.destacado, peso: .semibold)).foregroundStyle(Tema.texto)
            Text(p.sinEmpezar ? "Cuando lo empieces, Claude te propone las tareas, con su descripción y lo que tardan. O empiézalo vacío."
                              : "Añádelas tú o deja que Claude te proponga cómo partirlo.")
                .font(Tema.fuente(.pequeno)).foregroundStyle(Tema.suave)
            HStack(spacing: Tema.Espacio.s) {
                Button { empezando = true } label: {
                    Text(p.sinEmpezar ? "Empezar con Claude" : "Trocear con Claude")
                        .font(Tema.fuente(.pequeno, peso: .semibold)).foregroundStyle(Tema.acentoTexto)
                        .padding(.horizontal, 14).padding(.vertical, 9)
                        .background(Tema.acento, in: Capsule())
                }
                .buttonStyle(.plain)
                if p.sinEmpezar {
                    Button { Task { _ = await datos.empieza(nil) } } label: {
                        Text("Empezar sin tareas")
                            .font(Tema.fuente(.pequeno, peso: .semibold)).foregroundStyle(Tema.texto)
                            .padding(.horizontal, 14).padding(.vertical, 9)
                            .background(Tema.fondo, in: Capsule())
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.top, 2)
        }
        .padding(Tema.Espacio.l)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Tema.carta2, in: RoundedRectangle(cornerRadius: Tema.Radio.carta, style: .continuous))
    }

    // MARK: tareas

    private static let grupos: [(String, String)] = [("activa", "En curso"), ("nueva", "Por hacer"), ("hecha", "Hecho")]

    private func tareas(_ p: Proyecto) -> some View {
        let ts = Array((p.tareas ?? []).enumerated())
        let hayCurso = ts.contains(where: { $0.element.columna == "activa" })
        return VStack(alignment: .leading, spacing: 0) {
            ForEach(Self.grupos, id: \.0) { par in
                grupoTareas(par.0, titulo: par.1, ts.filter { $0.element.columna == par.0 },
                            primero: par.0 == "activa" || (par.0 == "nueva" && !hayCurso))
            }
            HStack(spacing: Tema.Espacio.s) {
                TextField("Añadir tarea", text: $nueva)
                    .focused($enNueva)
                    .submitLabel(.done)
                    .onSubmit { anade() }
                    .padding(.horizontal, 12).frame(minHeight: 44)
                    .background(Tema.carta2, in: RoundedRectangle(cornerRadius: Tema.Radio.boton, style: .continuous))
                Button("Añadir") { anade() }
                    .font(Tema.fuente(.pequeno, peso: .semibold))
                    .disabled(nueva.trimmingCharacters(in: .whitespaces).isEmpty)
            }
            .padding(.top, Tema.Espacio.m)
        }
    }

    @ViewBuilder
    private func grupoTareas(_ e: String, titulo: String, _ grupo: [EnumeratedSequence<[TareaProyecto]>.Element], primero: Bool) -> some View {
        if !grupo.isEmpty || e == "nueva" {
            HStack {
                Text(titulo).font(Tema.fuente(.pequeno, peso: .semibold)).foregroundStyle(Tema.suave)
                Spacer()
                if e == "hecha" {
                    Button(verHechas ? "Ocultar" : "\(grupo.count) ›") { withAnimation(Tema.Muelle.pantalla) { verHechas.toggle() } }
                        .font(Tema.fuente(.pequeno)).foregroundStyle(Tema.suave)
                }
            }
            .padding(.top, primero ? 0 : Tema.Espacio.l)
            .padding(.bottom, 2)
            if e != "hecha" || verHechas {
                ForEach(grupo, id: \.element.id) { x in
                    if x.element.id != grupo.first?.element.id { Divider().overlay(Tema.linea) }
                    filaTarea(x.element, indice: x.offset)
                }
            }
        }
    }

    private func anade() {
        let t = nueva.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return }
        nueva = ""
        Task {
            await datos.nuevaTarea(t)
            enNueva = true
        }
    }

    private func filaTarea(_ t: TareaProyecto, indice: Int) -> some View {
        HStack(alignment: .top, spacing: Tema.Espacio.m) {
            Button {
                Task { await datos.estado(t.id, t.hecha ? "nueva" : "hecha") }
            } label: {
                ZStack {
                    Circle().stroke(t.hecha ? Tema.acento : t.estado == "activa" ? Tema.texto : Tema.tenue, lineWidth: 1.5)
                    if t.hecha { Circle().fill(Tema.acento) }
                    else if t.estado == "activa" { Circle().fill(Tema.texto).frame(width: 7, height: 7) }
                }
                .frame(width: 22, height: 22)
                .padding(.top, 1)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(t.hecha ? "Marcar como no hecha" : "Marcar como hecha")
            Button { elegida = Elegida(i: indice) } label: {
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(t.t)
                            .font(Tema.fuente(.texto)).foregroundStyle(t.hecha ? Tema.suave : Tema.texto)
                            .strikethrough(t.hecha)
                            .multilineTextAlignment(.leading)
                        let extra = [t.subtareas.isEmpty ? "" : "\(t.subHechas)/\(t.subtareas.count) subtareas",
                                     t.due.isEmpty ? "" : FechasES.corta(t.due),
                                     t.estado == "bloqueada" ? "bloqueada" : ""].filter { !$0.isEmpty }
                        if !t.hecha && !extra.isEmpty {
                            Text(extra.joined(separator: " · ")).font(Tema.fuente(.pequeno)).foregroundStyle(Tema.suave)
                        }
                    }
                    Spacer(minLength: Tema.Espacio.s)
                    if !t.hecha && t.min > 0 {
                        Text(duracionProyecto(t.min)).font(Tema.fuente(.pequeno)).foregroundStyle(Tema.suave).monospacedDigit()
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
        .padding(.vertical, 10)
    }

    // MARK: ruta

    @ViewBuilder private func ruta(_ p: Proyecto) -> some View {
        VStack(alignment: .leading, spacing: Tema.Espacio.l) {
            if p.hitos.contains(where: { !$0.dia.isEmpty }) || !p.limite.isEmpty {
                TiraHitos(proyecto: p).padding(.horizontal, 4)
            } else {
                Text("Ponle hitos con fecha (y una fecha límite en ··· si tiene) y aquí verás el camino.")
                    .font(Tema.fuente(.pequeno)).foregroundStyle(Tema.suave)
            }
            VStack(alignment: .leading, spacing: 0) {
                Text("Hitos").font(Tema.fuente(.pequeno, peso: .semibold)).foregroundStyle(Tema.suave).padding(.bottom, 6)
                ForEach(Array(p.hitos.enumerated()), id: \.offset) { i, h in
                    HStack(spacing: Tema.Espacio.m) {
                        Button {
                            var hs = p.hitos
                            hs[i].hecho.toggle()
                            Haptica.shared.toca(.marcar)
                            Task { await datos.ponHitos(hs) }
                        } label: { RomboHito(hecho: h.hecho).frame(width: 30, height: 30) }
                        .buttonStyle(.plain)
                        .accessibilityLabel(h.hecho ? "Marcar como no conseguido" : "Marcar como conseguido")
                        Button { hito = HitoEditado(i: i) } label: {
                            HStack {
                                Text(h.t).font(Tema.fuente(.texto)).foregroundStyle(h.hecho ? Tema.suave : Tema.texto)
                                Spacer()
                                Text(h.dia.isEmpty ? "sin fecha" : FechasES.corta(h.dia))
                                    .font(Tema.fuente(.pequeno)).foregroundStyle(Tema.suave).monospacedDigit()
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(.vertical, 4)
                }
                if !p.limite.isEmpty {
                    Button { poniendoLimite = true } label: {
                        HStack(spacing: Tema.Espacio.m) {
                            BanderaLimite().frame(width: 30, height: 30)
                            Text("Fecha límite").font(Tema.fuente(.texto)).foregroundStyle(Tema.texto)
                            Spacer()
                            Text(FechasES.corta(p.limite)).font(Tema.fuente(.pequeno)).foregroundStyle(Tema.suave)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .padding(.vertical, 4)
                }
                Button { hito = HitoEditado(i: p.hitos.count) } label: {
                    Label("Hito", systemImage: "plus").font(Tema.fuente(.pequeno, peso: .medium)).foregroundStyle(Tema.suave)
                }
                .buttonStyle(.plain)
                .padding(.top, 8)
            }
            let conFecha = (p.tareas ?? []).filter { !$0.due.isEmpty && !$0.hecha }.sorted { $0.due < $1.due }
            if !conFecha.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Tareas con fecha").font(Tema.fuente(.pequeno, peso: .semibold)).foregroundStyle(Tema.suave)
                    ForEach(conFecha) { t in
                        HStack {
                            Text(t.t).font(Tema.fuente(.texto)).foregroundStyle(Tema.texto)
                            Spacer()
                            Text(FechasES.corta(t.due)).font(Tema.fuente(.pequeno)).foregroundStyle(Tema.suave)
                        }
                    }
                }
            }
        }
    }

    // MARK: notas

    private func bloqueNotas(_ p: Proyecto) -> some View {
        TextEditor(text: $notas)
            .focused($enNotas)
            .font(Tema.fuente(.texto))
            .foregroundStyle(Tema.texto)
            .scrollContentBackground(.hidden)
            .frame(minHeight: 320)
            .padding(10)
            .background(Tema.carta2, in: RoundedRectangle(cornerRadius: Tema.Radio.carta, style: .continuous))
            .overlay(alignment: .topLeading) {
                if notas.isEmpty && !enNotas {
                    Text("Lo que quieras apuntar del proyecto: ideas, medidas, enlaces…")
                        .font(Tema.fuente(.texto)).foregroundStyle(Tema.tenue)
                        .padding(.horizontal, 15).padding(.vertical, 18)
                        .allowsHitTesting(false)
                }
            }
            .onAppear { notas = p.notas ?? "" }
    }

    private func guardaNotas() {
        guard let a = datos.abierto, a.id == id, a.notas != nil, notas != (a.notas ?? "") else { return }
        let texto = notas
        Task { await datos.edita(["notas": texto]) }
    }
}

// MARK: - la hoja de una tarea

/// Título, estado, descripción, estimación, fecha y subtareas. Se guarda al cerrar (y antes de mover el estado o tocar
/// una subtarea, porque el servidor cambia los ids).
struct HojaTareaProyecto: View {
    let indice: Int
    @Environment(\.dismiss) private var cierra
    @State private var datos = DatosProyectos.shared
    @State private var titulo = ""
    @State private var desc = ""
    @State private var estima = ""
    @State private var conFecha = false
    @State private var fecha = Date()
    @State private var antes: (t: String, desc: String, estima: String, due: String) = ("", "", "", "")
    @State private var nuevaSub = ""
    @State private var confirmaBorrar = false
    @State private var cargada = false

    private var t: TareaProyecto? {
        guard let ts = datos.abierto?.tareas, ts.indices.contains(indice) else { return nil }
        return ts[indice]
    }

    var body: some View {
        NavigationStack {
            Form {
                if let t {
                    Section {
                        Picker("Estado", selection: Binding(get: { t.columna }, set: { e in Task { await mueve(e) } })) {
                            Text("Por hacer").tag("nueva")
                            Text("En curso").tag("activa")
                            Text("Hecho").tag("hecha")
                        }
                        .pickerStyle(.segmented)
                        TextField("Qué hay que hacer", text: $titulo, axis: .vertical).lineLimit(1...4)
                            .font(Tema.fuente(.destacado, peso: .semibold))
                    }
                    .listRowBackground(Tema.carta)
                    Section {
                        TextField("Qué hay que hacer exactamente", text: $desc, axis: .vertical).lineLimit(3...12)
                    } header: { Text("Descripción").textCase(nil) }
                    .listRowBackground(Tema.carta)
                    Section {
                        TextField("1h30, 45m…", text: $estima)
                            .keyboardType(.asciiCapable)
                            .autocorrectionDisabled()
                            .textInputAutocapitalization(.never)
                        HStack(spacing: Tema.Espacio.s) {
                            ForEach([15, 30, 60, 120, 240], id: \.self) { m in
                                Button(estimacionProyecto(m)) { estima = estimacionProyecto(m) }
                                    .font(Tema.fuente(.pequeno, peso: .medium))
                                    .padding(.horizontal, 10).padding(.vertical, 6)
                                    .background(Tema.carta2, in: Capsule())
                                    .buttonStyle(.plain)
                            }
                        }
                        Toggle("Fecha", isOn: $conFecha.animation())
                        if conFecha { DatePicker("Día", selection: $fecha, displayedComponents: .date) }
                    } header: { Text("Estimación y fecha").textCase(nil) }
                    footer: { Text("Con fecha (o en curso) la tarea sale también en Pendientes, en Hoy y en los avisos.") }
                    .listRowBackground(Tema.carta)
                    Section {
                        ForEach(t.subtareas) { s in
                            HStack(spacing: Tema.Espacio.m) {
                                Button { Task { await guarda(); await datos.marcaSubtarea(s) } } label: {
                                    Image(systemName: s.hecha ? "checkmark.square.fill" : "square")
                                        .font(.system(size: 19)).foregroundStyle(s.hecha ? Tema.acento : Tema.tenue)
                                }
                                .buttonStyle(.plain)
                                .accessibilityLabel(s.hecha ? "Desmarcar" : "Marcar como hecha")
                                Text(s.t).foregroundStyle(s.hecha ? Tema.suave : Tema.texto).strikethrough(s.hecha)
                            }
                            .swipeActions {
                                Button(role: .destructive) { Task { await guarda(); await datos.borraSubtarea(s) } } label: { Label("Borrar", systemImage: "trash") }
                            }
                        }
                        HStack {
                            TextField("Añadir subtarea", text: $nuevaSub).submitLabel(.done).onSubmit { anadeSub() }
                            Button("Añadir") { anadeSub() }
                                .buttonStyle(.borderless)
                                .disabled(nuevaSub.trimmingCharacters(in: .whitespaces).isEmpty)
                        }
                    } header: {
                        Text(t.subtareas.isEmpty ? "Subtareas" : "Subtareas · \(t.subHechas)/\(t.subtareas.count)").textCase(nil)
                    }
                    .listRowBackground(Tema.carta)
                    Section {
                        Button("Borrar tarea", role: .destructive) { confirmaBorrar = true }
                    }
                    .listRowBackground(Tema.carta)
                } else {
                    Text("Esta tarea ya no está.").foregroundStyle(Tema.suave).listRowBackground(Tema.carta)
                }
            }
            .scrollContentBackground(.hidden)
            .background(Tema.fondo)
            .navigationTitle(datos.abierto?.nombre ?? "Tarea")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Listo") { Task { if await guarda() { cierra() } } }
                }
            }
            .tostada(datos.aviso) { datos.aviso = nil }
            .confirmationDialog("¿Borrar la tarea?", isPresented: $confirmaBorrar, titleVisibility: .visible) {
                Button("Borrar", role: .destructive) {
                    guard let t else { return }
                    cierra()
                    Task { await datos.borraTarea(t) }
                }
            } message: { Text("Con su descripción y sus subtareas. Se puede deshacer un momento.") }
        }
        .onAppear { carga() }
        .presentationDetents([.large])
        .interactiveDismissDisabled(cambiada)
    }

    private var cambiada: Bool {
        titulo != antes.t || desc != antes.desc || estima != antes.estima || (conFecha ? Fecha.dia(fecha) : "") != antes.due
    }

    private func carga() {
        guard let t, !cargada else { return }
        cargada = true
        titulo = t.t
        desc = t.desc
        estima = estimacionProyecto(t.min)
        conFecha = !t.due.isEmpty
        fecha = FechasES.fecha(t.due) ?? Date()
        antes = (t.t, t.desc, estimacionProyecto(t.min), t.due)
    }

    /// Lo cambiado, de una vez. false si la estimación no se entiende (y no cierra).
    @discardableResult
    private func guarda() async -> Bool {
        guard let t else { return true }
        let due = conFecha ? Fecha.dia(fecha) : ""
        let tt = titulo.trimmingCharacters(in: .whitespacesAndNewlines)
        let dd = desc.trimmingCharacters(in: .whitespacesAndNewlines)
        var min: Int?
        if estima != antes.estima {
            guard let m = minutosProyecto(estima) else {
                datos.avisa("La estimación se escribe así: 45m, 1h30 o 2h", error: true)
                return false
            }
            min = m
        }
        let cambios = (t: !tt.isEmpty && tt != antes.t ? tt : nil, desc: dd != antes.desc ? dd : nil, due: due != antes.due ? due : nil)
        guard cambios.t != nil || cambios.desc != nil || cambios.due != nil || min != nil else { return true }
        await datos.editaTarea(t.id, t: cambios.t, desc: cambios.desc, min: min, due: cambios.due)
        if let n = self.t {
            antes = (n.t, n.desc, estimacionProyecto(n.min), n.due)
            titulo = n.t
            estima = estimacionProyecto(n.min)
        }
        return true
    }

    private func mueve(_ e: String) async {
        await guarda()
        guard let t, t.columna != e else { return }
        await datos.estado(t.id, e)
    }

    private func anadeSub() {
        let s = nuevaSub.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !s.isEmpty else { return }
        nuevaSub = ""
        Task {
            await guarda()
            if let t { await datos.nuevaTarea(s, padre: t.id) }
        }
    }
}

// MARK: - empezar, con Claude

struct HojaEmpezar: View {
    @Environment(\.dismiss) private var cierra
    @State private var datos = DatosProyectos.shared
    @State private var plan: PlanProyecto?
    @State private var pensando = true
    @State private var fallo: String?
    @State private var cambio = ""

    private var sinEmpezar: Bool { datos.abierto?.sinEmpezar ?? true }

    var body: some View {
        NavigationStack {
            List {
                if pensando {
                    HStack(spacing: Tema.Espacio.m) {
                        ProgressView().tint(Tema.suave)
                        Text("Claude lo está pensando… (medio minuto, más o menos)").foregroundStyle(Tema.suave)
                    }
                    .listRowBackground(Tema.carta)
                } else if let fallo {
                    Text("No ha salido: \(fallo). Puedes pedirlo otra vez o empezarlo sin tareas.")
                        .foregroundStyle(Tema.peligro).listRowBackground(Tema.carta)
                }
                if let plan, !pensando {
                    let total = plan.tareas.filter(\.si).reduce(0) { $0 + $1.min }
                    Section {
                        ForEach(plan.tareas.indices, id: \.self) { i in filaTarea(i) }
                    } header: {
                        Text("\(plan.tareas.count) tareas" + (total > 0 ? ", unas \(duracionProyecto(total))" : "")).textCase(nil)
                    } footer: {
                        Text("Quita lo que no quieras. Lo cambias todo después, tarea a tarea.")
                    }
                    .listRowBackground(Tema.carta)
                    if !plan.hitos.isEmpty {
                        Section {
                            ForEach(plan.hitos.indices, id: \.self) { i in filaHito(i) }
                        } header: { Text("Hitos").textCase(nil) }
                        .listRowBackground(Tema.carta)
                    }
                }
                if !pensando {
                    Section {
                        HStack {
                            TextField("¿Qué cambio? «menos tareas», «sin comprar nada»…", text: $cambio, axis: .vertical).lineLimit(1...3)
                            Button("Rehacer") { Task { await pide(cambio) } }
                                .buttonStyle(.borderless)
                                .disabled(cambio.trimmingCharacters(in: .whitespaces).isEmpty && plan != nil)
                        }
                    }
                    .listRowBackground(Tema.carta)
                }
            }
            .listStyle(.insetGrouped)
            .scrollContentBackground(.hidden)
            .background(Tema.fondo)
            .navigationTitle(sinEmpezar ? "Empezar \(datos.abierto?.nombre ?? "")" : "Trocear \(datos.abierto?.nombre ?? "")")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancelar") { cierra() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(sinEmpezar ? "Empezar" : "Añadir") {
                        Task { if await datos.empieza(plan) { cierra() } }
                    }
                    .disabled(pensando || !(plan?.tareas.contains(where: \.si) ?? false))
                }
            }
            .safeAreaInset(edge: .bottom) {
                if sinEmpezar && !pensando {
                    Button("Empezar sin tareas") { Task { if await datos.empieza(nil) { cierra() } } }
                        .font(Tema.fuente(.pequeno, peso: .semibold)).foregroundStyle(Tema.texto)
                        .padding(.horizontal, 16).padding(.vertical, 10)
                        .background(Tema.carta2, in: Capsule())
                        .padding(.bottom, 8)
                }
            }
        }
        .task { await pide("") }
        .presentationDetents([.large])
    }

    private func pide(_ c: String) async {
        pensando = true
        fallo = nil
        do {
            let nuevo = try await datos.propuesta(cambio: c, previa: c.isEmpty ? nil : plan)
            withAnimation(Tema.Muelle.pantalla) { plan = nuevo }
            cambio = ""
        } catch {
            fallo = error.localizedDescription
        }
        pensando = false
    }

    private func filaTarea(_ i: Int) -> some View {
        let x = plan!.tareas[i]
        return Button {
            plan?.tareas[i].si.toggle()
            Haptica.shared.toca(.marcar)
        } label: {
            HStack(alignment: .top, spacing: Tema.Espacio.m) {
                Image(systemName: x.si ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 20)).foregroundStyle(x.si ? Tema.texto : Tema.tenue)
                VStack(alignment: .leading, spacing: 3) {
                    HStack(alignment: .firstTextBaseline) {
                        Text(x.t).font(Tema.fuente(.texto, peso: .semibold)).foregroundStyle(Tema.texto)
                        Spacer(minLength: Tema.Espacio.s)
                        Text(duracionProyecto(x.min)).font(Tema.fuente(.pequeno)).foregroundStyle(Tema.suave).monospacedDigit()
                    }
                    if !x.desc.isEmpty {
                        Text(x.desc).font(Tema.fuente(.pequeno)).foregroundStyle(Tema.suave).lineLimit(2)
                    }
                    if !x.subtareas.isEmpty {
                        Text("\(x.subtareas.count) subtareas").font(Tema.fuente(.pequeno)).foregroundStyle(Tema.tenue)
                    }
                }
                .opacity(x.si ? 1 : 0.45)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func filaHito(_ i: Int) -> some View {
        let h = plan!.hitos[i]
        return Button {
            plan?.hitos[i].si.toggle()
        } label: {
            HStack(spacing: Tema.Espacio.m) {
                Image(systemName: h.si ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 20)).foregroundStyle(h.si ? Tema.texto : Tema.tenue)
                RomboHito(hecho: false)
                Text(h.t).foregroundStyle(Tema.texto)
                Spacer()
                Text(h.dia.isEmpty ? "" : FechasES.corta(h.dia)).font(Tema.fuente(.pequeno)).foregroundStyle(Tema.suave)
            }
            .opacity(h.si ? 1 : 0.45)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

// MARK: - un hito y la fecha límite

struct HojaHito: View {
    let indice: Int
    @Environment(\.dismiss) private var cierra
    @State private var datos = DatosProyectos.shared
    @State private var t = ""
    @State private var conFecha = true
    @State private var fecha = Date()
    @State private var hecho = false

    private var hitos: [HitoProyecto] { datos.abierto?.hitos ?? [] }
    private var nuevo: Bool { !hitos.indices.contains(indice) }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Hito (p. ej. «Todo comprado»)", text: $t)
                    Toggle("Con fecha", isOn: $conFecha.animation())
                    if conFecha { DatePicker("Día", selection: $fecha, displayedComponents: .date) }
                    if !nuevo { Toggle("Conseguido", isOn: $hecho) }
                }
                .listRowBackground(Tema.carta)
                if !nuevo {
                    Section {
                        Button("Quitar el hito", role: .destructive) {
                            var hs = hitos
                            hs.remove(at: indice)
                            cierra()
                            Task { await datos.ponHitos(hs) }
                        }
                    }
                    .listRowBackground(Tema.carta)
                }
            }
            .scrollContentBackground(.hidden)
            .background(Tema.fondo)
            .navigationTitle(nuevo ? "Hito nuevo" : "Hito")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancelar") { cierra() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Guardar") {
                        var hs = hitos
                        let h = HitoProyecto(t: t.trimmingCharacters(in: .whitespacesAndNewlines), dia: conFecha ? Fecha.dia(fecha) : "", hecho: hecho)
                        if nuevo { hs.append(h) } else { hs[indice] = h }
                        hs.sort { ($0.dia.isEmpty ? "9999" : $0.dia) < ($1.dia.isEmpty ? "9999" : $1.dia) }
                        cierra()
                        Task { await datos.ponHitos(hs) }
                    }
                    .disabled(t.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
        }
        .onAppear {
            if !nuevo {
                let h = hitos[indice]
                t = h.t
                conFecha = !h.dia.isEmpty
                fecha = FechasES.fecha(h.dia) ?? Date()
                hecho = h.hecho
            }
        }
        .presentationDetents([.medium, .large])
    }
}

struct HojaLimite: View {
    @Environment(\.dismiss) private var cierra
    @State private var datos = DatosProyectos.shared
    @State private var fecha = Date()

    var body: some View {
        NavigationStack {
            Form {
                DatePicker("Fecha límite", selection: $fecha, displayedComponents: .date)
                    .datePickerStyle(.graphical)
                    .listRowBackground(Tema.carta)
                if !(datos.abierto?.limite.isEmpty ?? true) {
                    Button("Quitar la fecha límite", role: .destructive) {
                        cierra()
                        Task { await datos.edita(["limite": ""]) }
                    }
                    .listRowBackground(Tema.carta)
                }
            }
            .scrollContentBackground(.hidden)
            .background(Tema.fondo)
            .navigationTitle("Fecha límite")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancelar") { cierra() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Guardar") {
                        let d = Fecha.dia(fecha)
                        cierra()
                        Task { await datos.edita(["limite": d]) }
                    }
                }
            }
        }
        .onAppear { if let l = datos.abierto?.limite, let f = FechasES.fecha(l) { fecha = f } }
        .presentationDetents([.large])
    }
}
