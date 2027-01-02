import Charts
import SwiftUI

/// Salud → Móvil (como en la web). Desde el 02/01/2027 sale de la captura de Tiempo de uso que compartes con Tom cada
/// domingo (TiempoDeUso.swift; la lee el bot con Claude y la Pi la guarda por semana: GET /api/pantalla → semanas):
/// la media al día de la última semana frente al objetivo del plan, los días por encima (aproximados: salen de la
/// altura de las barras), cuántas semanas van dentro, las últimas 12 semanas y las apps que más usaste.

struct RespuestaPantalla: Decodable {
    struct Nombre: Decodable, Hashable { var n: String; var s: Int }
    struct Semana: Decodable, Identifiable {
        var desde: String
        var parcial: Bool
        var nDias: Int
        var mediaS: Int?
        var objetivoS: Int
        var dias: [String: Int]
        var encima: Int
        var apps: [Nombre]
        var cambioPct: Int?
        var id: String { desde }

        enum CodingKeys: String, CodingKey {
            case desde, parcial, dias, encima, apps
            case nDias = "n_dias", mediaS = "media_s", objetivoS = "objetivo_s", cambioPct = "cambio_pct"
        }
    }
    var semanas: [Semana]?
    var objetivoS: Int?

    enum CodingKeys: String, CodingKey {
        case semanas
        case objetivoS = "objetivo_s"
    }
}

struct CartaMovil: View {
    @State private var r: RespuestaPantalla?
    @State private var sel: Date?

    private func hm(_ segundos: Double) -> String {
        let m = Int((segundos / 60).rounded())
        return String(m / 60) + " h " + (m % 60 < 10 ? "0" : "") + String(m % 60)
    }

    /// Las semanas con media, de la más antigua a la más reciente.
    private var semanas: [RespuestaPantalla.Semana] { (r?.semanas ?? []).filter { $0.mediaS != nil } }

    var body: some View {
        VStack(alignment: .leading, spacing: Tema.Espacio.m) {
            TituloCarta(titulo: "Móvil", detalle: r?.objetivoS.map { "objetivo: menos de " + String($0 / 3600) + " h al día" })
            if r == nil {
                Text("Cargando…").font(Tema.fuente(.texto)).foregroundStyle(Tema.suave)
            } else if let u = semanas.last {
                cifras(u)
                grafica()
                apps(u)
                Text("Sale de la captura de Tiempo de uso que compartes con Tom el domingo. Los días por encima son aproximados: salen de la altura de las barras.")
                    .font(Tema.fuente(.pequeno)).foregroundStyle(Tema.tenue)
            } else {
                Text("Aún no hay ninguna semana. El domingo, haz una captura de Ajustes → Tiempo de uso → Ver toda la actividad (Semana) y compártela con Tom.")
                    .font(Tema.fuente(.texto)).foregroundStyle(Tema.suave)
            }
        }
        .carta()
        .task { await carga() }
    }

    private func cifras(_ u: RespuestaPantalla.Semana) -> some View {
        let media = Double(u.mediaS ?? 0)
        let cerradas = semanas.filter { !$0.parcial }
        let dentro = cerradas.filter { ($0.mediaS ?? 0) <= $0.objetivoS }.count
        var extra: [String] = u.parcial ? ["a medias"] : []
        if let c = u.cambioPct { extra.append((c > 0 ? "+" : "") + String(c) + " %") }
        let etiqueta = "al día, semana del " + FechasES.corta(u.desde) + (extra.isEmpty ? "" : " (" + extra.joined(separator: ", ") + ")")
        let horas = String(u.objetivoS / 3600) + " h"
        return HStack(alignment: .top, spacing: Tema.Espacio.m) {
            cifra(hm(media), etiqueta, mal: media > Double(u.objetivoS))
            cifra(u.dias.isEmpty ? "—" : String(u.encima) + " de " + String(u.dias.count), "días por encima de " + horas,
                  mal: u.encima > 0)
            cifra(cerradas.isEmpty ? "—" : String(dentro) + " de " + String(cerradas.count), "semanas dentro del objetivo", mal: false)
        }
    }

    private func cifra(_ valor: String, _ etiqueta: String, mal: Bool) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(valor).font(.system(size: 22, weight: .bold, design: .rounded)).monospacedDigit()
                .foregroundStyle(mal ? Tema.peligro : Tema.texto)
            Text(etiqueta).font(Tema.fuente(.pequeno)).foregroundStyle(Tema.suave).fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder
    private func grafica() -> some View {
        let puntos = semanas.compactMap { s -> (Date, String, Double, Bool)? in
            guard let m = s.mediaS, let f = FechasES.fecha(s.desde) else { return nil }
            return (f, s.desde, Double(m) / 60, m > s.objetivoS)
        }
        Chart {
            ForEach(puntos, id: \.1) { p in
                BarMark(x: .value("Semana", p.0, unit: .weekOfYear), y: .value("Minutos", p.2))
                    .cornerRadius(3)
                    .foregroundStyle(p.3 ? Tema.peligro : Tema.acento)
            }
            if let obj = r?.objetivoS {
                RuleMark(y: .value("Objetivo", Double(obj) / 60))
                    .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 4]))
                    .foregroundStyle(Tema.suave)
            }
        }
        .chartYAxis {
            AxisMarks(values: .stride(by: 60)) { v in
                AxisGridLine()
                AxisValueLabel { Text(String(Int((v.as(Double.self) ?? 0) / 60)) + " h") }
            }
        }
        .chartXSelection(value: $sel)
        .frame(height: 170)
        .accessibilityLabel("Media diaria del móvil por semana, últimas 12 semanas")
        if let sel, let p = puntos.min(by: { abs($0.0.timeIntervalSince(sel)) < abs($1.0.timeIntervalSince(sel)) }) {
            Lectura(texto: "Semana del " + FechasES.corta(p.1) + " · " + hm(p.2 * 60) + " al día")
        }
    }

    private func apps(_ u: RespuestaPantalla.Semana) -> some View {
        let top = Double(max(1, u.apps.map(\.s).max() ?? 1))
        return VStack(alignment: .leading, spacing: Tema.Espacio.s) {
            ForEach(u.apps, id: \.self) { a in
                FilaAppMovil(nombre: a.n, segundos: a.s, dias: max(1, u.nDias), top: top)
            }
        }
    }

    private func carga() async {
        guard let d = try? await API.datos("/api/pantalla") else { return }
        if let x = try? JSONDecoder().decode(RespuestaPantalla.self, from: d) {
            withAnimation(Tema.Muelle.pantalla) { r = x }
        }
    }
}

/// Una app de la semana: su rato al día y la barra (aparte: en una sola expresión el compilador no podía).
private struct FilaAppMovil: View {
    let nombre: String
    let segundos: Int
    let dias: Int
    let top: Double

    private var alDia: String {
        let m = Int((Double(segundos) / Double(dias) / 60).rounded())
        return String(m / 60) + " h " + (m % 60 < 10 ? "0" : "") + String(m % 60) + "/día"
    }

    var body: some View {
        let parte: Double = Double(segundos) / top
        VStack(alignment: .leading, spacing: 3) {
            HStack {
                Text(nombre).font(Tema.fuente(.pequeno, peso: .semibold)).foregroundStyle(Tema.texto)
                Spacer()
                Text(alDia).font(Tema.fuente(.pequeno)).monospacedDigit().foregroundStyle(Tema.suave)
            }
            GeometryReader { g in
                ZStack(alignment: .leading) {
                    Capsule().fill(Tema.linea)
                    Capsule().fill(Tema.acento).frame(width: g.size.width * parte)
                }
            }
            .frame(height: 7)
        }
    }
}
