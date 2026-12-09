import SwiftUI

// Contra qué gasto va lo que te devuelven (09/12, Yago: «pago una cena para 4 y me hacen 3 Bizums: van contra la cena»).
// El ingreso lleva `contra` (el id del gasto) y la categoría de ese gasto; el servidor (~/gastos, clean) la mantiene
// igual aunque cambies la del gasto. En el gasto se ve lo que te han devuelto y tu parte.

extension DatosGastos {
    /// El gasto con ese id (nil si no hay o ya no está).
    func gastoDe(_ id: String) -> Movimiento? {
        id.isEmpty ? nil : estado?.gastos.first { $0.id == id }
    }

    /// «La Tasca · 80,00 €»: para enseñar contra qué va un ingreso.
    func nombreContra(_ id: String) -> String? {
        gastoDe(id).map { "\($0.titulo(nombreCat($0.cat))) · \(Eur.texto($0.importe))" }
    }

    /// Lo que te han devuelto de un gasto, sin contar el ingreso `sin` (el que se está editando).
    func devolucionesDe(_ gasto: String, sin: String = "") -> [ResumenGastos.IngresoCiclo] {
        guard !gasto.isEmpty else { return [] }
        return (estado?.ingresos ?? []).filter { $0.tipo == "devuelve" && $0.contra == gasto && $0.id != sin }
            .sorted { $0.dia < $1.dia }
    }

    func devueltoDe(_ gasto: String, sin: String = "") -> Double {
        devolucionesDe(gasto, sin: sin).reduce(0) { $0 + $1.importe }
    }

    /// Los gastos contra los que puede ir lo que entra el día `dia`: del ciclo (los de un viaje no), de 60 días antes a
    /// 7 después, lo más reciente primero. Con `busqueda`, lo que la contenga en todo el historial.
    func candidatosContra(dia: String, busqueda: String = "") -> [Movimiento] {
        let q = ReglasGastos.norma(busqueda)
        let ref = FechaGasto.fecha(dia) ?? Date()
        let cal = Calendar.current
        let desde = FechaGasto.dia(cal.date(byAdding: .day, value: -60, to: ref) ?? ref)
        let hasta = FechaGasto.dia(cal.date(byAdding: .day, value: 7, to: ref) ?? ref)
        return (estado?.gastos ?? []).filter { g in
            guard g.viaje.isEmpty, g.importe > 0 else { return false }
            if q.isEmpty { return g.dia >= desde && g.dia <= hasta }
            let texto = "\(g.comercio) \(g.nota) \(nombreCat(g.cat)) \(Eur.campo(g.importe))"
            return ReglasGastos.norma(texto).contains(q)
        }
        .sorted { $0.dia != $1.dia ? $0.dia > $1.dia : $0.id > $1.id }
        .prefix(80).map { $0 }
    }
}

/// La lista para elegir el gasto. Sirve empujada (EditorIngreso) y en una hoja (Apuntar): elegir cierra.
struct SelectorContra: View {
    /// El día del ingreso: se proponen los gastos de alrededor.
    let dia: String
    /// El ingreso que se edita ("" si es nuevo): lo suyo no cuenta como «ya te han devuelto».
    var ingreso = ""
    @Binding var contra: String
    @Environment(\.dismiss) private var cierra
    @State private var datos = DatosGastos.shared
    @State private var busqueda = ""

    var body: some View {
        let lista = datos.candidatosContra(dia: dia, busqueda: busqueda)
        List {
            Section {
                if busqueda.isEmpty { fila(nil) }
                ForEach(lista) { fila($0) }
                if lista.isEmpty {
                    Text(busqueda.isEmpty ? "No hay gastos cerca de ese día." : "No hay nada que coincida.")
                        .font(Tema.fuente(.texto)).foregroundStyle(Tema.suave)
                        .listRowBackground(Tema.carta)
                }
            } footer: {
                Text("Lo que te devuelven resta de ese gasto y lo que queda es tu parte. Va a la categoría del gasto.")
            }
        }
        .searchable(text: $busqueda, prompt: "Buscar gasto")
        .scrollContentBackground(.hidden)
        .background(Tema.fondo.ignoresSafeArea())
        .navigationTitle("Contra qué gasto")
        .navigationBarTitleDisplayMode(.inline)
        .tint(Tema.acento)
    }

    private func fila(_ g: Movimiento?) -> some View {
        let elegido = (g?.id ?? "") == contra
        return Button {
            Haptica.shared.toca(.marcar)
            contra = g?.id ?? ""
            cierra()
        } label: {
            HStack(spacing: Tema.Espacio.m) {
                if let g {
                    Circle().fill(datos.color(g.cat)).frame(width: 8, height: 8)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(g.titulo(datos.nombreCat(g.cat))).foregroundStyle(Tema.texto).lineLimit(1)
                        Text(subtitulo(g)).font(Tema.fuente(.pequeno)).foregroundStyle(Tema.suave).lineLimit(1)
                    }
                    Spacer()
                    Text(Eur.texto(g.importe)).monospacedDigit().foregroundStyle(Tema.texto)
                } else {
                    Text("Ninguno: solo la categoría").foregroundStyle(Tema.texto)
                    Spacer()
                }
                Image(systemName: "checkmark").foregroundStyle(Tema.acento).opacity(elegido ? 1 : 0)
            }
            .font(Tema.fuente(.texto))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .listRowBackground(Tema.carta)
        .accessibilityAddTraits(elegido ? .isSelected : [])
    }

    private func subtitulo(_ g: Movimiento) -> String {
        let vuelto = datos.devueltoDe(g.id, sin: ingreso)
        return [FechaGasto.titulo(g.dia), datos.nombreCat(g.cat),
                vuelto > 0 ? "ya te han devuelto \(Eur.texto(vuelto))" : ""].filter { !$0.isEmpty }.joined(separator: " · ")
    }
}

/// En el gasto: lo que te han devuelto contra él y tu parte (lo que queda).
struct DevueltoDeGasto: View {
    let gasto: String
    /// El importe del gasto (el del campo, si lo estás cambiando).
    let importe: Double
    @State private var datos = DatosGastos.shared

    var body: some View {
        let vueltas = datos.devolucionesDe(gasto)
        if !vueltas.isEmpty {
            VStack(alignment: .leading, spacing: Tema.Espacio.s) {
                Text("Te han devuelto").font(Tema.fuente(.pequeno)).foregroundStyle(Tema.suave)
                ForEach(vueltas) { i in
                    HStack {
                        Text(i.titulo).foregroundStyle(Tema.texto).lineLimit(1)
                        Text(FechaGasto.titulo(i.dia)).font(Tema.fuente(.pequeno)).foregroundStyle(Tema.suave)
                        Spacer()
                        Text("−" + Eur.texto(i.importe)).monospacedDigit().foregroundStyle(Tema.acento)
                    }
                }
                Divider().overlay(Tema.linea)
                HStack {
                    Text("Tu parte").fontWeight(.semibold).foregroundStyle(Tema.texto)
                    Spacer()
                    Text(Eur.texto(importe - vueltas.reduce(0) { $0 + $1.importe }))
                        .fontWeight(.semibold).monospacedDigit().foregroundStyle(Tema.texto)
                        .contentTransition(.numericText())
                }
            }
            .font(Tema.fuente(.texto))
            .carta()
            .accessibilityElement(children: .combine)
        }
    }
}
