import SwiftUI

// Las piezas del planificador: el anillo de lo hecho, el rombo de un hito, la bandera de la fecha límite y la tira con
// los hitos de un proyecto (como en static/proyectos.html).

struct AnilloProyecto: View {
    let pct: Int
    var tam: CGFloat = 24
    /// Sin empezar o sin tareas: el círculo punteado.
    var vacio = false
    var conCifra = false

    private var grosor: CGFloat { conCifra ? max(3, tam * 0.07) : max(2.5, tam * 0.1) }

    var body: some View {
        ZStack {
            Circle()
                .stroke(vacio ? Tema.suave.opacity(0.7) : Tema.linea,
                        style: StrokeStyle(lineWidth: grosor, dash: vacio ? [2.5, 2.5] : []))
            if !vacio && pct > 0 {
                Circle()
                    .trim(from: 0, to: CGFloat(min(pct, 100)) / 100)
                    .stroke(Tema.texto, style: StrokeStyle(lineWidth: grosor, lineCap: .round))
                    .rotationEffect(.degrees(-90))
            }
            if conCifra && !vacio {
                HStack(alignment: .firstTextBaseline, spacing: 1) {
                    Text("\(pct)").font(.system(size: tam * 0.3, weight: .bold)).monospacedDigit()
                    Text("%").font(.system(size: tam * 0.18, weight: .semibold))
                }
                .foregroundStyle(Tema.texto)
            }
        }
        .padding(grosor / 2)
        .frame(width: tam, height: tam)
        .accessibilityElement()
        .accessibilityLabel(vacio ? "Sin tareas" : "\(pct) % hecho")
    }
}

struct RomboHito: View {
    var hecho: Bool

    var body: some View {
        RoundedRectangle(cornerRadius: 1.5)
            .fill(hecho ? Tema.texto : Tema.fondo)
            .overlay(RoundedRectangle(cornerRadius: 1.5).stroke(Tema.texto, lineWidth: 1.5))
            .frame(width: 9, height: 9)
            .rotationEffect(.degrees(45))
            .frame(width: 14, height: 14)
    }
}

struct BanderaLimite: View {
    var body: some View {
        ZStack(alignment: .topLeading) {
            Rectangle().fill(Tema.texto).frame(width: 2, height: 13)
            Path { p in
                p.move(to: CGPoint(x: 2, y: 0))
                p.addLine(to: CGPoint(x: 9, y: 4))
                p.addLine(to: CGPoint(x: 2, y: 8))
                p.closeSubpath()
            }
            .fill(Tema.texto)
        }
        .frame(width: 10, height: 13, alignment: .topLeading)
        .frame(width: 14, height: 14)
    }
}

/// Los hitos con fecha de un proyecto en una línea, con hoy y la fecha límite al final.
struct TiraHitos: View {
    let proyecto: Proyecto

    private struct Marca: Identifiable {
        let id = UUID()
        var p: Double
        var texto: String
        var tipo: Int   // 0 hito, 1 hito hecho, 2 límite, 3 hoy
    }

    private var tramo: (desde: String, total: Int) {
        let hoy = Fecha.hoy()
        let fechas = proyecto.hitos.map(\.dia).filter { !$0.isEmpty } + (proyecto.limite.isEmpty ? [] : [proyecto.limite])
        let inicio = proyecto.empezado.isEmpty ? (proyecto.creado.isEmpty ? hoy : proyecto.creado) : proyecto.empezado
        let desde = ([inicio] + fechas).min() ?? hoy
        var fin = fechas.max() ?? FechasES.masDias(hoy, 30)
        if FechasES.entre(desde, fin) < 7 { fin = FechasES.masDias(desde, 7) }
        return (desde, max(1, FechasES.entre(desde, fin)))
    }

    private func pos(_ dia: String) -> Double {
        let t = tramo
        return min(1, max(0, Double(FechasES.entre(t.desde, dia)) / Double(t.total)))
    }

    private var marcas: [Marca] {
        var m = proyecto.hitos.filter { !$0.dia.isEmpty }.map {
            Marca(p: pos($0.dia), texto: "\($0.t)\n\(FechasES.corta($0.dia))", tipo: $0.hecho ? 1 : 0)
        }
        if !proyecto.limite.isEmpty { m.append(Marca(p: pos(proyecto.limite), texto: "Límite\n\(FechasES.corta(proyecto.limite))", tipo: 2)) }
        let hoy = Fecha.hoy()
        if FechasES.entre(tramo.desde, hoy) >= 0 && pos(hoy) < 1 { m.append(Marca(p: pos(hoy), texto: "hoy", tipo: 3)) }
        return m.sorted { $0.p < $1.p }
    }

    var body: some View {
        let ms = marcas
        let hoyP = pos(Fecha.hoy())
        GeometryReader { geo in
            let w = geo.size.width
            ZStack(alignment: .topLeading) {
                Capsule().fill(Tema.linea).frame(width: w, height: 2).offset(y: 7)
                Capsule().fill(Tema.texto).frame(width: w * hoyP, height: 2).offset(y: 7)
                ForEach(ms) { x in
                    marca(x)
                        .fixedSize()
                        .alignmentGuide(.leading) { d in d.width * ancla(x.p) - w * x.p }
                }
            }
        }
        .frame(height: 52)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(ms.filter { $0.tipo != 3 }.map { $0.texto.replacingOccurrences(of: "\n", with: ", ") }.joined(separator: "; "))
    }

    private func ancla(_ p: Double) -> CGFloat { p < 0.08 ? 0 : p > 0.92 ? 1 : 0.5 }

    @ViewBuilder private func marca(_ x: Marca) -> some View {
        let alineado: HorizontalAlignment = x.p < 0.08 ? .leading : x.p > 0.92 ? .trailing : .center
        VStack(alignment: alineado, spacing: 5) {
            switch x.tipo {
            case 2: BanderaLimite()
            case 3: Rectangle().fill(Tema.texto).frame(width: 1.5, height: 14)
            default: RomboHito(hecho: x.tipo == 1)
            }
            Text(x.texto)
                .font(.system(size: 11, weight: x.tipo >= 2 ? .semibold : .regular))
                .foregroundStyle(x.tipo >= 2 ? Tema.texto : Tema.suave)
                .multilineTextAlignment(x.p < 0.08 ? .leading : x.p > 0.92 ? .trailing : .center)
        }
    }
}

/// «Ahora · 4 de 7 tareas · quedan unas 2 h 30 · límite 15 ene».
func metaProyecto(_ p: Proyecto) -> String {
    var x = [Horizonte.nombre(p.horizonte)]
    if p.total > 0 { x.append("\(p.hechas) de \(p.total) tareas") }
    if p.quedan_min > 0 { x.append("quedan unas \(duracionProyecto(p.quedan_min))") }
    if !p.limite.isEmpty {
        let n = FechasES.entre(Fecha.hoy(), p.limite)
        let cuanto = n < 0 ? " (pasada)" : n == 0 ? " (hoy)" : n <= 14 ? " (en \(n) días)" : ""
        x.append("límite \(FechasES.corta(p.limite))\(cuanto)")
    }
    return x.joined(separator: " · ")
}

/// Lo que va debajo del nombre en la lista.
func lineaProyecto(_ p: Proyecto) -> String {
    if p.horizonte == "futuro" { return p.limite.isEmpty ? "" : "límite \(FechasES.corta(p.limite))" }
    if p.sinEmpezar { return "sin empezar" }
    if !p.limite.isEmpty { return "límite \(FechasES.corta(p.limite))" }
    return p.siguiente.isEmpty ? "sin tareas" : p.siguiente
}
