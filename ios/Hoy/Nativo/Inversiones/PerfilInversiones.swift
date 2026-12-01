import SwiftUI

/// La pestaña Perfil: tu contexto para la review del domingo. Lo que quede vacío, la review lo supone y lo pregunta.
/// Sincronizada con invest (01/12), el perfil de riesgo es el del comité de invest (se guarda allí) y la referencia, la de
/// tu cartera de invest.
struct PerfilInversiones: View {
    let perfil: PerfilInv
    @State private var datos = DatosInversiones.shared
    @State private var p = PerfilInv()
    @State private var edad = ""
    @State private var aportacion = ""
    @State private var perdidas = ""
    @State private var intereses = ""
    @State private var caida = ""
    @State private var maxEmpresa = ""

    private var sincronizada: Bool { datos.inf?.sincronizada == true && perfil.riesgo != nil }

    /// La declaración en la que estás: los intereses que se apuntan son de ese año.
    private var ejercicio: String { String(datos.inf?.declaracion?.ejercicio ?? Calendar.current.component(.year, from: Date())) }

    private func conCampos(_ base: PerfilInv) -> PerfilInv {
        var x = base
        x.edad = Int(edad.trimmingCharacters(in: .whitespaces))
        x.aportacion = DineroES.numero(aportacion) ?? 0
        x.perdidasPrevias = DineroES.numero(perdidas) ?? 0
        var i = perfil.intereses ?? [:]
        if let n = DineroES.numero(intereses), n > 0 { i[ejercicio] = n } else { i[ejercicio] = nil }
        x.intereses = i
        if var r = x.riesgo {
            if let c = DineroES.numero(caida) { r.caida = c / 100 }
            if let m = DineroES.numero(maxEmpresa) { r.maxEmpresa = m / 100 }
            x.riesgo = r
        }
        // esto se guarda aparte, al tocarlo (NoMiresInvAjuste, MultasInvCarta): no cuenta como «sin guardar»
        x.noMires = perfil.noMires; x.diaMirar = perfil.diaMirar; x.multas = perfil.multas
        return x
    }
    @State private var guardando = false

    private var cambiado: Bool {
        conCampos(p) != perfil
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Tema.Espacio.l) {
            NoMiresInvAjuste(perfil: perfil)
            Text("Lo lee la review del domingo. Lo que dejes vacío lo supondrá y te lo preguntará.")
                .font(Tema.fuente(.pequeno)).foregroundStyle(Tema.suave)
                .fixedSize(horizontal: false, vertical: true)

            grupo("Tú") {
                campo("Edad", "años", $edad, numero: true)
                campo("Aportación mensual (€)", "200", $aportacion, numero: true)
                eleccion("¿Es estable?", [(nil, "Sin decir"), (true, "Sí"), (false, "No")], $p.estable)
                campo("Fondo de emergencia", "Sí, 6 meses de gastos", $p.emergencia)
            }
            if sincronizada, p.riesgo != nil {
                grupo("Perfil de riesgo (el de invest)") {
                    eleccion("Tolerancia al riesgo", [(1, "1 · Muy baja"), (2, "2 · Baja"), (3, "3 · Media"), (4, "4 · Alta"), (5, "5 · Muy alta")],
                             Binding(get: { p.riesgo?.nivel ?? 3 }, set: { p.riesgo?.nivel = $0 }))
                    Stepper(value: Binding(get: { p.riesgo?.horizonte ?? 10 }, set: { p.riesgo?.horizonte = $0 }), in: 1...40) {
                        Text("Horizonte: \(p.riesgo?.horizonte ?? 10) años").font(Tema.fuente(.texto)).foregroundStyle(Tema.texto)
                    }
                    .padding(.vertical, 4)
                    campo("Caída que aguantarías (%)", "30", $caida, numero: true)
                    campo("Máximo en una empresa (%)", "10", $maxEmpresa, numero: true)
                    Text("Cambiarlo aquí lo cambia en el comité de invest. Compara con \(perfil.referencia), la referencia de tu cartera de invest.")
                        .font(Tema.fuente(.pequeno)).foregroundStyle(Tema.suave)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.top, 4)
                }
                grupo("Objetivo") {
                    campoLargo("Objetivo", "Crecimiento a largo plazo, entrada de un piso en 2032…", $p.objetivo)
                }
                grupo("Cuentas") {
                    campo("Broker(s)", "Trade Republic", $p.broker)
                }
            } else {
                grupo("Objetivo y riesgo") {
                    campo("Horizonte", "10+ años", $p.horizonte)
                    campoLargo("Objetivo", "Crecimiento a largo plazo, entrada de un piso en 2032…", $p.objetivo)
                    eleccion("Tolerancia al riesgo", [("", "Sin decir"), ("baja", "Baja"), ("media", "Media"), ("alta", "Alta")], $p.tolerancia)
                    campo("Caída que aguantarías sin vender", "-30 %", $p.caida)
                }
                grupo("Cuentas") {
                    campo("Broker(s)", "Trade Republic", $p.broker)
                    campo("Referencia para comparar", "VWCE.DE", $p.referencia, mayusculas: true)
                }
            }
            grupo("Impuestos") {
                eleccion("Dónde tributas", [("comun", "Régimen común"), ("foral", "Navarra o País Vasco")],
                         Binding(get: { p.regimen ?? "comun" }, set: { p.regimen = $0 }))
                campo("Intereses de la cuenta en \(ejercicio) (€)", "0", $intereses, numero: true)
                campo("Pérdidas de años anteriores (€)", "0", $perdidas, numero: true)
            }
            grupo("Notas para el analista") {
                TextField("Un gasto grande previsto, que no quieres cripto…", text: $p.notas, axis: .vertical)
                    .lineLimit(3...6)
                    .font(Tema.fuente(.texto)).foregroundStyle(Tema.texto)
                    .padding(.vertical, 6)
            }

            Button(action: guarda) {
                HStack {
                    if guardando { ProgressView().tint(Tema.acentoTexto) }
                    Text(guardando ? "Guardando…" : cambiado ? "Guardar" : "Guardado")
                }
                .font(Tema.fuente(.texto, peso: .semibold))
                .foregroundStyle(Tema.acentoTexto)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 12)
                .background(cambiado ? Tema.acento : Tema.tenue, in: RoundedRectangle(cornerRadius: Tema.Radio.boton, style: .continuous))
            }
            .buttonStyle(.plain)
            .disabled(!cambiado || guardando)
        }
        .onAppear(perform: rellena)
        .onChange(of: perfil) { _, _ in rellena() }
    }

    private func rellena() {
        p = perfil
        edad = perfil.edad.map(String.init) ?? ""
        aportacion = DineroES.campo(perfil.aportacion)
        perdidas = (perfil.perdidasPrevias ?? 0) == 0 ? "" : DineroES.campo(perfil.perdidasPrevias)
        intereses = perfil.intereses?[ejercicio].map { DineroES.campo($0) } ?? ""
        caida = perfil.riesgo.map { DineroES.campo(($0.caida * 1000).rounded() / 10) } ?? ""
        maxEmpresa = perfil.riesgo.map { DineroES.campo(($0.maxEmpresa * 1000).rounded() / 10) } ?? ""
    }

    private func guarda() {
        guard !guardando else { return }
        guardando = true
        var x = conCampos(p)
        x.referencia = x.referencia.trimmingCharacters(in: .whitespaces).uppercased()
        Task {
            _ = await datos.guardaPerfil(x)
            guardando = false
        }
    }

    // MARK: piezas

    private func grupo<Contenido: View>(_ titulo: String, @ViewBuilder _ contenido: () -> Contenido) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(titulo).estiloEtiqueta().foregroundStyle(Tema.suave).padding(.bottom, Tema.Espacio.s)
            contenido()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .carta()
    }

    private func campo(_ titulo: String, _ pista: String, _ texto: Binding<String>, numero: Bool = false,
                       mayusculas: Bool = false) -> some View {
        HStack(spacing: Tema.Espacio.m) {
            Text(titulo).font(Tema.fuente(.texto)).foregroundStyle(Tema.texto)
            Spacer(minLength: Tema.Espacio.s)
            TextField(pista, text: texto)
                .font(Tema.fuente(.texto)).foregroundStyle(Tema.texto)
                .multilineTextAlignment(.trailing)
                .keyboardType(numero ? .decimalPad : .default)
                .textInputAutocapitalization(mayusculas ? .characters : .sentences)
                .autocorrectionDisabled(mayusculas)
                .frame(maxWidth: 190)
        }
        .padding(.vertical, 8)
    }

    private func campoLargo(_ titulo: String, _ pista: String, _ texto: Binding<String>) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(titulo).font(Tema.fuente(.texto)).foregroundStyle(Tema.texto)
            TextField(pista, text: texto, axis: .vertical)
                .lineLimit(1...3)
                .font(Tema.fuente(.texto)).foregroundStyle(Tema.texto)
        }
        .padding(.vertical, 8)
    }

    private func eleccion<V: Hashable>(_ titulo: String, _ opciones: [(V, String)], _ valor: Binding<V>) -> some View {
        HStack(spacing: Tema.Espacio.m) {
            Text(titulo).font(Tema.fuente(.texto)).foregroundStyle(Tema.texto)
            Spacer(minLength: Tema.Espacio.s)
            Picker(titulo, selection: valor) {
                ForEach(Array(opciones.enumerated()), id: \.offset) { _, o in Text(o.1).tag(o.0) }
            }
            .labelsHidden()
            .tint(Tema.acento)
        }
        .padding(.vertical, 4)
    }
}
