import SwiftUI
import UIKit

/// Pendientes en nativo (lo de static/pendientes.html): las tareas del vault con su día y su hora, «Leer luego», lo que
/// toca revisar y las notas recientes. Apuntar arriba, completar con un toque (o deslizando), posponer, cambiar y
/// borrar con «Deshacer». Sin red, los cambios van a la cola y se mandan al volver.
struct PantallaPendientes: View {
    enum Seccion: Hashable { case tareas, leer, vault, proyectos }   // proyectos: el planificador (Proyectos/)

    @State private var datos = DatosPendientes.shared
    @State private var seccion = Seccion.tareas
    @State private var viendoBoard = false
    @State private var busca = ""
    @State private var nueva = ""
    @State private var nuevaDia: String? = Fecha.hoy()
    @State private var nuevaHora: String?
    @State private var nuevaAvisar = false
    @State private var eligiendoCuando = false
    @State private var enviando = false
    @State private var editando: TareaVault?
    @State private var abiertos: Set<String> = []
    @FocusState private var escribiendo: Bool
    @ObservedObject private var navegador = Navegador.shared
    @Environment(\.openURL) private var abre

    var body: some View {
        VStack(spacing: Tema.Espacio.m) {
            cabecera
            if seccion != .proyectos {
                apuntar
                CampoBusqueda(texto: $busca, pista: "Buscar en \(seccion == .tareas ? "tareas" : seccion == .leer ? "Leer luego" : "el vault")")
                    .padding(.horizontal, Tema.Espacio.l)
            }
            SelectorPildoras(opciones: [(Seccion.tareas, "Por fecha · \(datos.cuentaTareas)"),
                                        (Seccion.leer, "Leer luego · \(datos.bandeja?.leer.count ?? 0)"),
                                        (Seccion.vault, "Vault"),
                                        (Seccion.proyectos, "Proyectos")],
                             seleccion: $seccion)
            if seccion == .proyectos {
                ListaProyectosVista()
            } else {
                lista
            }
        }
        .padding(.top, Tema.Espacio.s)
        .tostada(datos.aviso) { datos.quitaAviso() }
        .task { await datos.carga() }
        // «/pendientes.html?nueva=1» (el control «Apuntar una tarea»): directo al campo, tras entrar la pantalla
        .onChange(of: navegador.apuntarTarea, initial: true) { _, pedido in
            guard pedido else { return }
            navegador.apuntarTarea = false
            seccion = .tareas
            Task {
                try? await Task.sleep(for: .milliseconds(350))
                escribiendo = true
            }
        }
        // «/proyectos.html» (la casilla de Hoy, un hito del Calendario): a la pestaña Proyectos; el proyecto lo abre ella
        .onChange(of: navegador.abreProyecto, initial: true) { _, pedido in
            if pedido != nil { seccion = .proyectos }
        }
        .environment(\.locale, FechasES.locale)
        .sheet(item: $editando) { t in
            HojaTarea(titulo: "Cambiar tarea", texto: t.t, dia: t.dia, hora: t.horaTexto,
                      alGuardar: { texto, dia, hora in await datos.edita(t, texto: texto, due: dia, hora: hora) },
                      alBorrar: { await datos.borra(t) },
                      estado: t.estadoBoard, alMover: { e in await datos.mueve(t, a: e) },
                      avisar: t.avisar == true,
                      alGuardarConAviso: { texto, dia, hora, avisar in
                          await datos.edita(t, texto: texto, due: dia, hora: hora, avisar: avisar)
                      })
        }
        .fullScreenCover(isPresented: $viendoBoard) { BoardHorizontal(datos: datos) }
        // las notas rápidas (el botón «Notas», o /notas.html desde un enlace): al cerrarlas, lo que pasó a tarea ya está
        .sheet(isPresented: $navegador.verNotas, onDismiss: { Task { await datos.recarga() } }) { PantallaNotas() }
        .sheet(isPresented: $eligiendoCuando) {
            HojaTarea(titulo: "Cuándo", dia: nuevaDia, hora: nuevaHora, conTexto: false,
                      alGuardar: { _, dia, hora in
                          nuevaDia = dia
                          nuevaHora = hora
                      })
        }
    }

    // MARK: cabecera y apuntar

    private var cabecera: some View {
        VStack(alignment: .leading, spacing: Tema.Espacio.xs) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(datos.cuentaTareas == 0 ? "Todo al día" : datos.cuentaTareas == 1 ? "1 tarea" : "\(datos.cuentaTareas) tareas")
                        .estiloEtiqueta().foregroundStyle(Tema.suave)
                        .contentTransition(.numericText())
                    Text("Pendientes").font(Tema.fuente(.titulo)).foregroundStyle(Tema.texto)
                }
                Spacer()
                if datos.cargando && datos.bandeja == nil {
                    ProgressView().tint(Tema.suave)
                }
                Button { navegador.verNotas = true } label: {
                    Label("Notas", systemImage: "lightbulb")
                        .font(Tema.fuente(.pequeno, peso: .medium)).foregroundStyle(Tema.texto)
                        .padding(.horizontal, 12).padding(.vertical, 7)
                        .background(Tema.carta2, in: Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityHint("Abre las notas rápidas: ideas que aún no son tareas")
                Button { viendoBoard = true } label: {
                    Label("Board", systemImage: "rectangle.split.3x1")
                        .font(Tema.fuente(.pequeno, peso: .medium)).foregroundStyle(Tema.texto)
                        .padding(.horizontal, 12).padding(.vertical, 7)
                        .background(Tema.carta2, in: Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityHint("Abre el board en horizontal")
            }
            if let copia = datos.copia {
                Label(API.notaCopia(copia), systemImage: "wifi.slash")
                    .font(Tema.fuente(.pequeno)).foregroundStyle(Tema.aviso)
            }
        }
        .padding(.horizontal, Tema.Espacio.l)
    }

    private var apuntar: some View {
        VStack(alignment: .leading, spacing: Tema.Espacio.s) {
            TextField("Apuntar una tarea…", text: $nueva)
                .font(Tema.fuente(.destacado))
                .foregroundStyle(Tema.texto)
                .focused($escribiendo)
                .submitLabel(.done)
                .onSubmit { envia() }
                .accessibilityLabel("Qué tienes que hacer")
            HStack(spacing: Tema.Espacio.s) {
                Button {
                    escribiendo = false
                    eligiendoCuando = true
                } label: {
                    Label(Self.etiqueta(nuevaDia, nuevaHora), systemImage: "calendar")
                        .font(Tema.fuente(.pequeno, peso: .medium))
                        .foregroundStyle(Tema.texto)
                        .padding(.horizontal, 12).padding(.vertical, 7)
                        .background(Tema.carta2, in: Capsule())
                        .contentTransition(.interpolate)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Cuándo: \(Self.etiqueta(nuevaDia, nuevaHora))")
                // «Notificar»: Tom avisa cada hora (9:00–22:00) el día que toca, hasta tacharla. Sin día, hoy
                Button {
                    Haptica.shared.toca(.marcar)
                    nuevaAvisar.toggle()
                    if nuevaAvisar && nuevaDia == nil { nuevaDia = Fecha.hoy() }
                } label: {
                    Label("Notificar", systemImage: nuevaAvisar ? "bell.fill" : "bell")
                        .font(Tema.fuente(.pequeno, peso: .medium))
                        .foregroundStyle(nuevaAvisar ? Tema.acentoTexto : Tema.texto)
                        .padding(.horizontal, 12).padding(.vertical, 7)
                        .background(nuevaAvisar ? Tema.acento : Tema.carta2, in: Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Notificar cada hora")
                .accessibilityValue(nuevaAvisar ? "Sí" : "No")
                Spacer()
                Button(action: envia) {
                    Image(systemName: "arrow.up")
                        .font(.system(size: 15, weight: .bold))
                        .foregroundStyle(Tema.acentoTexto)
                        .frame(width: 34, height: 34)
                        .background(nueva.trimmingCharacters(in: .whitespaces).isEmpty ? Tema.tenue : Tema.acento, in: Circle())
                }
                .disabled(nueva.trimmingCharacters(in: .whitespaces).isEmpty || enviando)
                .accessibilityLabel("Añadir tarea")
            }
        }
        .carta(relleno: Tema.Espacio.m)
        .padding(.horizontal, Tema.Espacio.l)
        .animation(Tema.Muelle.toque, value: nuevaDia)
    }

    private func envia() {
        guard !enviando, !nueva.trimmingCharacters(in: .whitespaces).isEmpty else { return }
        enviando = true
        Haptica.shared.toca(.marcar)
        Task {
            if await datos.apunta(nueva, due: nuevaDia, hora: nuevaHora, avisar: nuevaAvisar) {
                nueva = ""
                nuevaDia = Fecha.hoy()
                nuevaHora = nil
                nuevaAvisar = false
            }
            enviando = false
        }
    }

    /// «Hoy · 10:00», «Mañana», «vie 14», «Sin fecha»
    static func etiqueta(_ dia: String?, _ hora: String?) -> String {
        guard let dia else { return "Sin fecha" }
        let n = FechasES.entre(Fecha.hoy(), dia)
        let d = n == 0 ? "Hoy" : n == 1 ? "Mañana" : FechasES.diaSemana(dia)
        return d + (hora.map { " · \($0)" } ?? "")
    }

    // MARK: la lista

    private var lista: some View {
        List {
            switch seccion {
            case .tareas: seccionTareas
            case .leer: seccionLeer
            case .vault: seccionVault
            case .proyectos: EmptyView()   // va aparte, en ListaProyectosVista
            }
        }
        .conFilasDeslizables()   // sobre las tareas (que se deslizan para completar), la sección pasa desde los bordes
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .listSectionSpacing(Tema.Espacio.m)
        .contentMargins(.bottom, 110, for: .scrollContent)   // el hueco de la barra
        .scrollDismissesKeyboard(.interactively)
        .refreshable { await datos.recarga() }
        .overlay { vacio }
        .animation(Tema.Muelle.pantalla, value: seccion)
    }

    @ViewBuilder private var vacio: some View {
        if !hayContenido && datos.bandeja != nil {
            VStack(spacing: Tema.Espacio.s) {
                Image(systemName: busca.isEmpty ? "checkmark.circle" : "magnifyingglass")
                    .font(.system(size: 34)).foregroundStyle(Tema.tenue)
                Text(busca.isEmpty ? textoVacio : "Nada con «\(busca)»")
                    .font(Tema.fuente(.texto)).foregroundStyle(Tema.suave)
                    .multilineTextAlignment(.center)
            }
            .padding(Tema.Espacio.xl)
            .allowsHitTesting(false)
        } else if datos.bandeja == nil, let error = datos.error {
            Text(error).font(Tema.fuente(.pequeno)).foregroundStyle(Tema.peligro).padding(Tema.Espacio.xl)
        }
    }

    private var hayContenido: Bool {
        switch seccion {
        case .tareas: return !datos.grupos(buscando: busca).isEmpty || !datos.deProyectos(buscando: busca).isEmpty
        case .leer: return !lecturas.isEmpty
        case .vault: return !revisar.isEmpty || !notas.isEmpty
        case .proyectos: return true
        }
    }

    private var textoVacio: String {
        switch seccion {
        case .tareas: return "Nada pendiente. Apunta algo arriba o díselo a Tom."
        case .leer: return "Comparte un enlace desde Safari con «Leer luego» y aparece aquí, resumido."
        case .vault: return "Nada que revisar ni nada nuevo en las dos últimas semanas."
        case .proyectos: return ""
        }
    }

    // MARK: tareas

    @ViewBuilder private var seccionTareas: some View {
        ForEach(datos.grupos(buscando: busca)) { g in
            Section {
                ForEach(g.tareas) { t in fila(t) }
            } header: {
                Text("\(g.titulo) · \(g.tareas.count)")
                    .estiloEtiqueta().foregroundStyle(g.vencidas ? Tema.peligro : Tema.suave)
            }
        }
        ForEach(datos.deProyectos(buscando: busca)) { g in
            let abierto = abiertos.contains(g.id) || !busca.isEmpty
            Section {
                Button {
                    Haptica.shared.toca(.marcar)
                    withAnimation(Tema.Muelle.pantalla) {
                        if abiertos.contains(g.id) { abiertos.remove(g.id) } else { abiertos.insert(g.id) }
                    }
                } label: {
                    HStack {
                        Text(g.grupo == "Curro" ? "Del curro" : "De tus proyectos")
                            .font(Tema.fuente(.destacado)).foregroundStyle(Tema.texto)
                        Text("· \(g.total)").font(Tema.fuente(.texto)).foregroundStyle(Tema.suave)
                        Spacer()
                        Image(systemName: "chevron.right")
                            .font(.system(size: 13, weight: .semibold)).foregroundStyle(Tema.tenue)
                            .rotationEffect(.degrees(abierto ? 90 : 0))
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .listRowBackground(Tema.carta)
                .accessibilityLabel("\(g.grupo == "Curro" ? "Del curro" : "De tus proyectos"), \(g.total) tareas")
                .accessibilityValue(abierto ? "Abierto" : "Plegado")
                if abierto {
                    ForEach(g.notas) { n in
                        Button {
                            if let url = n.abrir.flatMap(URL.init(string:)) { abre(url) }
                        } label: {
                            Label(n.nota, systemImage: "doc.text")
                                .font(Tema.fuente(.pequeno, peso: .semibold)).foregroundStyle(Tema.acento)
                        }
                        .buttonStyle(.plain)
                        .listRowBackground(Tema.carta)
                        ForEach(n.tareas) { t in fila(t, conNota: false) }
                    }
                }
            }
        }
    }

    private func fila(_ t: TareaVault, conNota: Bool = true) -> some View {
        let fija = t.fija == true
        return FilaTarea(tarea: t, marcada: datos.marcadas.contains(t.id), conNota: conNota) {
            Task { await datos.hecha(t) }
        }
        .contentShape(Rectangle())
        .onTapGesture { if !fija { editando = t } }
        .listRowBackground(Tema.carta)
        .listRowSeparatorTint(Tema.linea)
        .swipeActions(edge: .leading, allowsFullSwipe: true) {
            Button { Task { await datos.hecha(t) } } label: { Label("Hecha", systemImage: "checkmark") }
                .tint(Tema.acento)
        }
        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
            if !fija {
                Button(role: .destructive) { Task { await datos.borra(t) } } label: { Label("Borrar", systemImage: "trash") }
                Button { Task { await datos.pospon(t, a: datos.manana(de: t)) } } label: {
                    Label("Mañana", systemImage: "arrow.turn.up.right")
                }
                .tint(Tema.aviso)
            }
        }
        .contextMenu {
            Button { Task { await datos.hecha(t) } } label: { Label("Marcar hecha", systemImage: "checkmark.circle") }
            if !fija {
                Button { editando = t } label: { Label("Cambiar", systemImage: "pencil") }
                MenuMover(tarea: t, datos: datos)
                Menu {
                    Button("Mañana") { Task { await datos.pospon(t, a: datos.manana(de: t)) } }
                    Button("Pasado mañana") { Task { await datos.pospon(t, a: FechasES.masDias(Fecha.hoy(), 2)) } }
                    Button("El lunes") { Task { await datos.pospon(t, a: HojaTarea.proximoLunes()) } }
                    Button("En una semana") { Task { await datos.pospon(t, a: FechasES.masDias(Fecha.hoy(), 7)) } }
                    if t.dia != nil {
                        Button("Quitar la fecha") { Task { await datos.pospon(t, a: nil) } }
                    }
                } label: {
                    Label("Posponer", systemImage: "calendar.badge.clock")
                }
                Button(role: .destructive) { Task { await datos.borra(t) } } label: { Label("Borrar", systemImage: "trash") }
            }
        }
    }

    // MARK: Leer luego

    private var lecturas: [LecturaVault] {
        (datos.bandeja?.leer ?? []).filter { $0.titulo.contieneBusqueda(busca) || ($0.resumen ?? "").contieneBusqueda(busca) }
    }

    @ViewBuilder private var seccionLeer: some View {
        if !lecturas.isEmpty {
            Section {
                ForEach(lecturas) { l in
                    FilaLectura(lectura: l)
                        .contentShape(Rectangle())
                        .onTapGesture { abreLectura(l) }
                        .listRowBackground(Tema.carta)
                        .listRowSeparatorTint(Tema.linea)
                        .swipeActions(edge: .leading, allowsFullSwipe: true) {
                            Button { Task { await datos.leido(l) } } label: { Label("Leído", systemImage: "checkmark") }
                                .tint(Tema.acento)
                        }
                        .contextMenu {
                            if let url = l.url.flatMap(URL.init(string:)), !(l.url ?? "").isEmpty {
                                Button { abre(url) } label: { Label("Abrir el enlace", systemImage: "safari") }
                                ShareLink(item: url) { Label("Compartir", systemImage: "square.and.arrow.up") }
                            }
                            if let nota = l.abrir.flatMap(URL.init(string:)) {
                                Button { abre(nota) } label: { Label("Abrir la nota", systemImage: "doc.text") }
                            }
                            Button { Task { await datos.leido(l) } } label: { Label("Marcar leído", systemImage: "checkmark.circle") }
                        }
                }
            } header: {
                Text("Sin leer · \(lecturas.count)").estiloEtiqueta().foregroundStyle(Tema.suave)
            }
        }
    }

    private func abreLectura(_ l: LecturaVault) {
        Haptica.shared.toca(.marcar)
        if let u = l.url, !u.isEmpty, let url = URL(string: u) { abre(url) }
        else if let url = l.abrir.flatMap(URL.init(string:)) { abre(url) }
    }

    // MARK: vault

    private var revisar: [RevisarVault] {
        (datos.bandeja?.revisar ?? []).filter { !$0.ruta.hasPrefix("Recursos/Leer luego/") && $0.titulo.contieneBusqueda(busca) }
    }

    private var notas: [NotaVault] {
        (datos.bandeja?.notas ?? []).filter { $0.titulo.contieneBusqueda(busca) || ($0.extracto ?? "").contieneBusqueda(busca) }
    }

    @ViewBuilder private var seccionVault: some View {
        if !revisar.isEmpty {
            Section {
                ForEach(revisar) { r in
                    Button {
                        if let url = r.abrir.flatMap(URL.init(string:)) { abre(url) }
                    } label: {
                        HStack {
                            Text(r.titulo).font(Tema.fuente(.texto)).foregroundStyle(Tema.texto).lineLimit(2)
                            Spacer(minLength: Tema.Espacio.s)
                            if let rv = r.review, !rv.isEmpty {
                                Text("desde \(FechasES.corta(rv))").font(Tema.fuente(.pequeno)).foregroundStyle(Tema.aviso)
                            }
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .listRowBackground(Tema.carta)
                    .listRowSeparatorTint(Tema.linea)
                }
            } header: {
                Text("Para revisar · \(revisar.count)").estiloEtiqueta().foregroundStyle(Tema.aviso)
            }
        }
        if !notas.isEmpty {
            Section {
                ForEach(notas) { n in
                    Button {
                        if let url = n.abrir.flatMap(URL.init(string:)) { abre(url) }
                    } label: {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(n.titulo).font(Tema.fuente(.destacado)).foregroundStyle(Tema.texto).lineLimit(2)
                            HStack(spacing: Tema.Espacio.s) {
                                if let tipo = n.tipo, !tipo.isEmpty {
                                    Text(tipo).font(Tema.fuente(.pequeno)).foregroundStyle(Tema.acento)
                                        .padding(.horizontal, 8).padding(.vertical, 2)
                                        .background(Tema.acentoSuave, in: Capsule())
                                }
                                if let c = n.cambio, !c.isEmpty {
                                    Text(FechasES.hace(c)).font(Tema.fuente(.pequeno)).foregroundStyle(Tema.suave)
                                }
                            }
                            if let e = n.extracto, !e.isEmpty {
                                Text(e).font(Tema.fuente(.pequeno)).foregroundStyle(Tema.suave).lineLimit(3)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .listRowBackground(Tema.carta)
                    .listRowSeparatorTint(Tema.linea)
                }
            } header: {
                Text("Lo último en tu vault").estiloEtiqueta().foregroundStyle(Tema.suave)
            }
        }
    }
}

// MARK: filas

private struct FilaTarea: View {
    let tarea: TareaVault
    let marcada: Bool
    let conNota: Bool
    let alMarcar: () -> Void

    private var dias: Int? { tarea.dia.map { FechasES.entre(Fecha.hoy(), $0) } }

    var body: some View {
        HStack(alignment: .top, spacing: Tema.Espacio.m) {
            Button(action: alMarcar) {
                Image(systemName: marcada ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 24))
                    .foregroundStyle(marcada ? Tema.acento : Tema.tenue)
                    .symbolEffect(.bounce, value: marcada)
                    .contentTransition(.symbolEffect(.replace))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Marcar hecha: \(tarea.t)")
            VStack(alignment: .leading, spacing: 2) {
                Text(tarea.t)
                    .font(Tema.fuente(.texto))
                    .foregroundStyle(marcada ? Tema.suave : Tema.texto)
                    .strikethrough(marcada, color: Tema.suave)
                    .multilineTextAlignment(.leading)
                if tarea.estadoBoard == .activa || tarea.estadoBoard == .bloqueada {
                    let color = tarea.estadoBoard == .bloqueada ? Tema.peligro : Tema.acento
                    Label(tarea.estadoBoard.nombre, systemImage: tarea.estadoBoard.icono)
                        .font(Tema.fuente(.etiqueta, peso: .semibold)).foregroundStyle(color)
                        .padding(.horizontal, 7).padding(.vertical, 1)
                        .background(color.opacity(0.12), in: Capsule())
                }
                if conNota, tarea.grupo != "Pendientes", let nota = tarea.nota, !nota.isEmpty {
                    Text(nota).font(Tema.fuente(.pequeno)).foregroundStyle(Tema.suave).lineLimit(1)
                }
            }
            Spacer(minLength: Tema.Espacio.s)
            if let dia = tarea.dia {
                let color = (dias ?? 0) < 0 ? Tema.peligro : (dias ?? 0) == 0 ? Tema.acento : Tema.suave
                let cuandoTexto: String = (tarea.avisar == true ? "🔔 " : "") + FechasES.cuando(dia)
                Text(cuandoTexto + (tarea.horaTexto.map { " \($0)" } ?? ""))
                    .font(Tema.fuente(.pequeno, peso: .medium))
                    .foregroundStyle(color)
                    .padding(.horizontal, 8).padding(.vertical, 3)
                    .background(color.opacity(0.12), in: Capsule())
                    .fixedSize()
            }
        }
        .padding(.vertical, 2)
        .animation(Tema.Muelle.toque, value: marcada)
    }
}

private struct FilaLectura: View {
    let lectura: LecturaVault

    private var tocaHoy: Bool {
        if let r = lectura.review, !r.isEmpty { return r <= Fecha.hoy() }
        return false
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(lectura.titulo).font(Tema.fuente(.destacado)).foregroundStyle(Tema.texto).lineLimit(2)
            HStack(spacing: 6) {
                if let m = lectura.minutos, m > 0 { Text("\(m) min"); Text("·") }
                if let g = lectura.guardado, !g.isEmpty { Text("guardado \(FechasES.hace(g))") }
                if tocaHoy {
                    Text("toca hoy").foregroundStyle(Tema.aviso)
                        .padding(.horizontal, 8).padding(.vertical, 2)
                        .background(Tema.aviso.opacity(0.14), in: Capsule())
                }
            }
            .font(Tema.fuente(.pequeno)).foregroundStyle(Tema.suave)
            if let r = lectura.resumen, !r.isEmpty {
                Text(r).font(Tema.fuente(.pequeno)).foregroundStyle(Tema.suave).lineLimit(3)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, 2)
    }
}
