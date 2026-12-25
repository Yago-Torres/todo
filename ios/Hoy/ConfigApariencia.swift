import SwiftUI

// Configurar → Apariencia y Pantallas. Todo cambia al momento (Aspecto es @Observable) y se guarda en el servidor,
// así que la web lo coge también.

private func colorDe(_ css: String) -> Color { Color(uiColor: UIColor(css: css)) }

/// Un color básico: el acento y el fondo que le van (los mismos cinco que /ajustes.html).
struct ColorBasico: Identifiable {
    let id: String
    let nombre: String
    let base: String
}

/// Configurar → Apariencia (26/12, Yago: Ajustes estaba «super cargado de temas viejos»; «haz lo mismo en Tom»).
/// Como en la web: la muestra, el aparato, un par de colores básicos y el modo. Fuera la rejilla de 22 temas y
/// «Personalizar» (fondo y acento libres, letras, esquinas, fondo de caracteres). Lo ya elegido sigue igual.
struct SeccionApariencia: View {
    /// Los aparatos que se ofrecen; uno que no esté aquí solo sale si es el que ya tienes puesto.
    static let aparatos = ["oficina", "tierra", "hardware", "solar", "plano", "conserje"]
    static let colores = [
        ColorBasico(id: "#4E7A62", nombre: "Verde", base: "#F2F2F2"),
        ColorBasico(id: "#5E81AC", nombre: "Azul", base: "#ECEFF4"),
        ColorBasico(id: "#C8734A", nombre: "Teja", base: "#F6EFE6"),
        ColorBasico(id: "#7C5CFF", nombre: "Violeta", base: "#F3F2F7"),
        ColorBasico(id: "#2B2B2B", nombre: "Tinta", base: "#F2F2F2"),
    ]

    private func enlace(_ clave: WritableKeyPath<Eleccion, String>) -> Binding<String> {
        Binding(get: { Aspecto.shared.eleccion[keyPath: clave] },
                set: { v in Aspecto.shared.cambia { $0[keyPath: clave] = v } })
    }

    var body: some View {
        let aspecto = Aspecto.shared
        let e = aspecto.eleccion
        let lista = (aspecto.catalogo?.aparatos ?? []).filter { Self.aparatos.contains($0.id) || $0.id == e.aparato }
        Section {
            MuestraApariencia()
                .listRowInsets(EdgeInsets(top: 12, leading: 12, bottom: 12, trailing: 12))
            if !lista.isEmpty {
                Picker("Aparato", selection: enlace(\.aparato)) {
                    ForEach(lista) { Text($0.nombre).tag($0.id) }
                }
            }
            colores(e)
            Picker("Modo", selection: enlace(\.modo)) {
                Text("Sistema").tag("sistema")
                Text("Claro").tag("claro")
                Text("Oscuro").tag("oscuro")
            }
            .pickerStyle(.segmented)
            InterruptorIconoTema()
        } header: {
            Text("Apariencia")
        } footer: {
            Text("Se guarda en el servidor: la web cambia igual. Con «Icono a juego», iOS avisa con un mensaje cada vez que cambia el icono.")
        }
        SeccionNoche()
    }

    private func colores(_ e: Eleccion) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(Self.colores) { c in
                    let elegido = c.id.uppercased() == e.acento.uppercased()
                    Button {
                        Haptica.shared.toca(.marcar)
                        TransicionCirculo.cambia {
                            Aspecto.shared.cambia { x in
                                x.acento = c.id
                                x.base = c.base
                            }
                        }
                    } label: {
                        HStack(spacing: 6) {
                            Circle().fill(colorDe(c.id)).frame(width: 14, height: 14)
                            Text(c.nombre).font(Tema.fuente(.pequeno)).foregroundStyle(Tema.texto)
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        .background(elegido ? Tema.acentoSuave : Tema.fondo, in: Capsule())
                        .overlay(Capsule().strokeBorder(elegido ? Tema.acento : Tema.linea, lineWidth: elegido ? 2 : 1))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(c.nombre)
                    .accessibilityAddTraits(elegido ? .isSelected : [])
                }
            }
            .padding(.vertical, 2)
        }
        .sinDeslizarSeccion()
    }
}

/// Una carta de muestra: un hábito marcado, una cifra y un botón, con el tema actual.
struct MuestraApariencia: View {
    var body: some View {
        VStack(alignment: .leading, spacing: Tema.Espacio.m) {
            Text("Hoy").font(Tema.fuente(.titulo)).foregroundStyle(Tema.texto)
            HStack(spacing: Tema.Espacio.m) {
                ZStack {
                    Circle().fill(Tema.acento)
                    Image(systemName: "checkmark").font(.system(size: 11, weight: .bold)).foregroundStyle(Tema.acentoTexto)
                }
                .frame(width: 24, height: 24)
                Text("Leer 20 min").font(Tema.fuente(.texto)).foregroundStyle(Tema.suave)
                    .strikethrough(true, color: Tema.tenue)
                Spacer()
                Text("plan").estiloEtiqueta().foregroundStyle(Tema.acento)
                    .padding(.horizontal, 8).padding(.vertical, 2)
                    .background(Tema.acentoSuave, in: Capsule())
            }
            .carta(relleno: Tema.Espacio.m)
            HStack(alignment: .bottom) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Pasos ayer").estiloEtiqueta().foregroundStyle(Tema.suave)
                    Text("8.430").font(Tema.fuente(.cifra)).monospacedDigit().foregroundStyle(Tema.texto)
                }
                Spacer()
                Text("Guardar")
                    .font(Tema.fuente(.destacado))
                    .foregroundStyle(Tema.acentoTexto)
                    .padding(.horizontal, 16).padding(.vertical, 9)
                    .background(Tema.acento, in: RoundedRectangle(cornerRadius: Tema.Radio.boton, style: .continuous))
            }
            .carta(relleno: Tema.Espacio.m)
        }
        .padding(Tema.Espacio.m)
        .background(Tema.fondo, in: RoundedRectangle(cornerRadius: Tema.Radio.carta + 6, style: .continuous))
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Vista previa de la apariencia")
    }
}

/// Configurar → Pantallas: el orden de la barra de abajo y de los bloques de Hoy.
struct SeccionPantallas: View {
    var body: some View {
        Section {
            NavigationLink("Barra de abajo") {
                EditorBloques(pantalla: "app-dock", todos: Dock.entradas.map { ($0.clave, $0.nombre) }, fijos: ["hoy"])
                    .navigationTitle("Barra de abajo")
                    .navigationBarTitleDisplayMode(.inline)
            }
            // todas las pantallas nativas del registro: las que ya usan PantallaEditable se editan; el resto, «pronto»
            ForEach(PantallasEditables.registradas(), id: \.clave) { p in
                if let bloques = PantallasEditables.bloques[p.clave] {
                    NavigationLink(p.nombre) {
                        EditorBloques(pantalla: p.clave, todos: bloques, fijos: [])
                            .navigationTitle(p.nombre)
                            .navigationBarTitleDisplayMode(.inline)
                    }
                } else {
                    LabeledContent(p.nombre) { Text("pronto") }
                        .foregroundStyle(Tema.suave)
                        .accessibilityHint("Esta pantalla aún no se puede editar")
                }
            }
        } header: {
            Text("Pantallas")
        } footer: {
            Text("Arrastra para ordenar y apaga lo que no quieras ver. Se guarda en el servidor.")
        }
    }
}

/// Lista reordenable con interruptor para mostrar u ocultar cada elemento. Guarda en Aspecto a cada cambio.
struct EditorBloques: View {
    let pantalla: String
    let todos: [(String, String)]
    let fijos: Set<String>
    @State private var orden: [String] = []
    @State private var ocultos: Set<String> = []

    private func nombre(_ id: String) -> String { todos.first { $0.0 == id }?.1 ?? id }

    var body: some View {
        List {
            ForEach(orden, id: \.self) { id in
                Toggle(isOn: Binding(
                    get: { !ocultos.contains(id) },
                    set: { visible in
                        if visible { ocultos.remove(id) } else { ocultos.insert(id) }
                        guarda()
                    })) {
                    Text(nombre(id)).foregroundStyle(ocultos.contains(id) ? Tema.suave : Tema.texto)
                }
                .disabled(fijos.contains(id))
                .listRowBackground(Tema.carta)
            }
            .onMove { origen, destino in
                orden.move(fromOffsets: origen, toOffset: destino)
                guarda()
            }
        }
        .environment(\.editMode, .constant(.active))
        .scrollContentBackground(.hidden)
        .background(Tema.fondo.ignoresSafeArea())
        .onAppear {
            let b = Aspecto.shared.bloques(pantalla)
            orden = b.aplica(todos.map { $0.0 }, visibles: false)
            ocultos = Set(b.ocultos).subtracting(fijos)
        }
    }

    private func guarda() {
        Haptica.shared.toca(.marcar)
        Aspecto.shared.ponBloques(pantalla, Bloques(orden: orden, ocultos: orden.filter { ocultos.contains($0) }))
    }
}
