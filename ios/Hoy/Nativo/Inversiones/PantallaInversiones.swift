import SwiftUI

/// Inversiones en nativo (lo de static/inversiones.html): Cartera, Planes, Mercado, Impuestos, Review, Pregunta y Perfil, con
/// las mismas cuentas que la web porque las hace el servidor. Las operaciones son las de tu cartera real de invest (01/12):
/// se apuntan allí, aquí no hay pestaña Operaciones (ni Explorar, que repetía el Discover de invest). «/inversiones.html?review=fecha» (el aviso del domingo) abre esa review.
struct PantallaInversiones: View {
    enum Vista: Hashable { case cartera, planes, mercado, impuestos, review, pregunta, perfil }

    @State private var datos = DatosInversiones.shared
    @State private var vista: Vista = .cartera
    @State private var webAbierta = false   // invest.yagotg.dev dentro de la app (WebInvest.swift)
    @ObservedObject private var navegador = Navegador.shared

    private let opciones: [(valor: Vista, titulo: String)] = [
        (.cartera, "Cartera"), (.planes, "Planes"), (.mercado, "Mercado"), (.impuestos, "Impuestos"), (.review, "Review"), (.pregunta, "Pregunta"), (.perfil, "Perfil"),
    ]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Tema.Espacio.l) {
                cabecera
                    .padding(.horizontal, Tema.Espacio.l)
                IslaSeccion(id: "inversion")   // el distrito financiero, con el zorro (rediseño: con «Hoy nuevo» encendido)
                    .padding(.horizontal, Tema.Espacio.l)
                SelectorPildoras(opciones: opciones, seleccion: $vista)
                Group {
                    if let copia = datos.copia {
                        Label(API.notaCopia(copia), systemImage: "wifi.slash")
                            .font(Tema.fuente(.pequeno)).foregroundStyle(Tema.aviso)
                    }
                    if let inf = datos.inf {
                        switch vista {
                        case .cartera: CarteraInversiones(inf: inf)
                        case .planes: PlanesInversiones(inf: inf)
                        case .mercado: MercadoInversiones()
                        case .impuestos: ImpuestosInversiones(inf: inf)
                        case .review: ReviewInversiones(inf: inf)
                        case .pregunta: PreguntaInversiones()
                        case .perfil: PerfilInversiones(perfil: inf.perfil)
                        }
                    } else {
                        Text(datos.cargando ? "Cargando la cartera…" : datos.error ?? "Sin datos todavía. Tira hacia abajo para cargar.")
                            .font(Tema.fuente(.texto)).foregroundStyle(datos.error == nil ? Tema.suave : Tema.peligro)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .carta()
                    }
                }
                .padding(.horizontal, Tema.Espacio.l)
            }
            .padding(.top, Tema.Espacio.s)
            .padding(.bottom, 120)
        }
        .scrollIndicators(.hidden)
        .scrollDismissesKeyboard(.interactively)
        .refreshable { await datos.carga() }
        .tostada(datos.aviso) { datos.quitaAviso() }
        .fullScreenCover(isPresented: $webAbierta) { PantallaWebInvest() }
        .task { await datos.carga() }
        .environment(\.locale, FechasES.locale)
        .onChange(of: vista) { _, v in Uso.apunta("inversiones:\(v)") }
        .onChange(of: navegador.reviewInversiones, initial: true) { _, fecha in
            guard let fecha else { return }
            navegador.reviewInversiones = nil
            datos.reviewElegida = fecha
            withAnimation(Tema.Muelle.pantalla) { vista = .review }
            Task { await datos.carga() }   // la review del domingo es nueva: la lista de fechas también
        }
    }

    private var cabecera: some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 2) {
                Text(datos.inf.flatMap { ($0.mirar ?? true) ? DineroES.eur($0.total.valor) : nil } ?? "Tu cartera")
                    .estiloEtiqueta().foregroundStyle(Tema.suave)
                    .contentTransition(.numericText())
                Text("Inversiones").font(Tema.fuente(.titulo)).foregroundStyle(Tema.texto)
            }
            Spacer()
            Button { webAbierta = true } label: {
                Label("Abrir invest", systemImage: "chart.line.uptrend.xyaxis")
                    .font(Tema.fuente(.pequeno, peso: .semibold))
                    .foregroundStyle(Tema.acentoTexto)
                    .padding(.horizontal, 14).padding(.vertical, 9)
                    .background(Tema.acento, in: Capsule())
            }
            .buttonStyle(.plain)
            .accessibilityHint("Abre invest.yagotg.dev dentro de Tom")
        }
    }
}
