import SwiftUI
import Observation

/// Un dato que se puede elegir al crear un widget (GET /api/series/catalogo, series.py en el servidor).
struct DatoCatalogo: Codable, Identifiable, Hashable {
    var id: String
    var n: String
    var sec: String
    var u: String
    var agg: String      // cómo se junta al agrupar: suma, media o ultimo
    var tipo: String     // serie (un valor por día) o reparto (partes de un todo ahora)
    var ruta: String
    var graficas: [String]
}

struct ParteSerie: Codable, Hashable {
    var n: String
    var v: Double?
    var d: String?
    var h: String?
}

/// «Proyecto de ahora» (series.py, proyectos.ahora): el primero de Ahora (o de este mes) para la casilla de Hoy.
struct ProyectoSerie: Codable, Hashable {
    struct Hito: Codable, Hashable {
        var t: String
        var dia: String?
        var hecho: Bool?
    }
    var id: String
    var nombre: String
    var horizonte: String?
    var pct: Int?
    var hechas: Int?
    var total: Int?
    var siguiente: String?
    var hito: Hito?
    var limite: String?
    var empezado: String?
}

/// Un dato día a día del último año (`v`, del más viejo al más nuevo), lo de ahora, su meta y sus partes.
struct SerieDato: Codable {
    var v: [Double?]?
    var ahora: Double?
    var meta: Double?
    var atrasadas: Int?
    var partes: [ParteSerie]?
    var error: Bool?
    var libre: [Int]?   // hábitos: 1 el día que no le tocaba (ya hecho en su semana o su mes, descanso, comodín…)
    var proyecto: ProyectoSerie?   // solo proyectos.ahora
}

struct RespuestaSeries: Codable {
    var desde: String
    var hasta: String
    var datos: [String: SerieDato]
}

/// Una opción de los selectores del creador (gráfica o periodo).
struct OpcionHub: Hashable, Identifiable {
    let id: String
    let n: String
}

/// Un widget del hub: qué dato, con qué gráfica y periodo, y dónde está en la rejilla de 8 columnas.
struct WidgetHub: Codable, Identifiable, Hashable {
    var id: String
    var dato: String
    var grafica: String
    var periodo: String
    var x: Int
    var y: Int
    var w: Int
    var h: Int
    // a tu manera (14/12): todo opcional, los widgets de antes se leen igual
    var titulo: String? = nil      // si no, el nombre del dato
    var color: String? = nil       // musgo, tinta, teja, cielo, ocre (sin él, el de siempre)
    var suave: Bool? = nil         // línea, área y puntos: curva en vez de rectas
    var grosor: String? = nil      // barras: fina, media, gruesa
    var objetivo: Double? = nil    // línea de referencia, en la unidad del dato (el sueño, en minutos)
    var media: Bool? = nil         // línea con la media del periodo
}

/// Los widgets del hub (guardados en este iPhone), el catálogo de datos y sus series. Mismas reglas que static/hub.html.
@MainActor @Observable
final class HubDatos {
    static let shared = HubDatos()
    static let graficas: [OpcionHub] = [OpcionHub(id: "cifra", n: "Cifra"), OpcionHub(id: "linea", n: "Línea"), OpcionHub(id: "area", n: "Área"),
                                        OpcionHub(id: "puntos", n: "Puntos"), OpcionHub(id: "barras", n: "Barras"), OpcionHub(id: "anillo", n: "Anillo"),
                                        OpcionHub(id: "calor", n: "Calor"), OpcionHub(id: "lista", n: "Lista"),
                                        OpcionHub(id: "proyecto", n: "Proyecto")]
    static let colores: [OpcionHub] = [OpcionHub(id: "", n: "El de siempre"), OpcionHub(id: "musgo", n: "Musgo"), OpcionHub(id: "tinta", n: "Tinta"),
                                       OpcionHub(id: "teja", n: "Teja"), OpcionHub(id: "cielo", n: "Cielo"), OpcionHub(id: "ocre", n: "Ocre")]
    static let grosores: [OpcionHub] = [OpcionHub(id: "fina", n: "Finas"), OpcionHub(id: "media", n: "Medias"), OpcionHub(id: "gruesa", n: "Gruesas")]
    /// Las gráficas de las series (línea, barras…): área y puntos también, que son la misma serie pintada de otra forma.
    static let deSerie: Set<String> = ["linea", "area", "puntos", "barras"]

    /// Las gráficas que admite un dato: las del catálogo, y donde hay línea, también área y puntos.
    func graficasDe(_ dato: String) -> [OpcionHub] {
        var ids = info(dato).graficas
        if let i = ids.firstIndex(of: "linea") { ids.insert(contentsOf: ["area", "puntos"], at: i + 1) }
        return ids.compactMap { id in Self.graficas.first { $0.id == id } }
    }
    static let periodos: [OpcionHub] = [OpcionHub(id: "hoy", n: "Hoy"), OpcionHub(id: "semana", n: "Semana"), OpcionHub(id: "mes", n: "Mes"), OpcionHub(id: "anio", n: "Año")]
    private static let clave = "hubWidgets"
    /// La casilla del proyecto de ahora (01/01/2027): arriba del todo, a lo ancho.
    static let casillaProyecto = WidgetHub(id: "i0", dato: "proyectos.ahora", grafica: "proyecto", periodo: "hoy", x: 0, y: 0, w: 8, h: 3)
    static let iniciales: [WidgetHub] = [
        casillaProyecto,
        WidgetHub(id: "i1", dato: "habitos.dia", grafica: "anillo", periodo: "hoy", x: 0, y: 3, w: 4, h: 3),
        WidgetHub(id: "i2", dato: "salud.pasos", grafica: "linea", periodo: "semana", x: 4, y: 3, w: 4, h: 3),
        WidgetHub(id: "i3", dato: "gastos.dia", grafica: "cifra", periodo: "mes", x: 0, y: 6, w: 8, h: 3),
        WidgetHub(id: "i4", dato: "pendientes.abiertas", grafica: "lista", periodo: "hoy", x: 0, y: 9, w: 4, h: 4),
        WidgetHub(id: "i5", dato: "salud.sueno", grafica: "barras", periodo: "semana", x: 4, y: 9, w: 4, h: 4),
        WidgetHub(id: "i6", dato: "cartera.valor", grafica: "linea", periodo: "mes", x: 0, y: 13, w: 8, h: 3),
        WidgetHub(id: "i7", dato: "calendario.proximos", grafica: "lista", periodo: "hoy", x: 0, y: 16, w: 4, h: 4),
        WidgetHub(id: "i8", dato: "carrera.km", grafica: "barras", periodo: "mes", x: 4, y: 16, w: 4, h: 4),
    ]

    private(set) var catalogo: [DatoCatalogo] = []
    private(set) var series: [String: SerieDato] = [:]
    var widgets: [WidgetHub] = []

    init() {
        if let d = Almacen.defaults.data(forKey: Self.clave), let w = try? JSONDecoder().decode([WidgetHub].self, from: d), !w.isEmpty {
            widgets = w
            // la casilla del proyecto de ahora (01/01/2027): una vez, arriba del todo (lo demás baja); si la quitas, no vuelve
            if !Almacen.defaults.bool(forKey: "hubProyectoPuesto") && !w.contains(where: { $0.dato == "proyectos.ahora" }) {
                widgets = [Self.casillaProyecto] + w.map { var x = $0; x.y += 3; return x }
                guarda()
            }
        } else {
            widgets = Self.iniciales
        }
        Almacen.defaults.set(true, forKey: "hubProyectoPuesto")
        if let r = Local.lee(Local.clave("GET", "/api/series/catalogo")), let c = try? JSONDecoder().decode([DatoCatalogo].self, from: r.cuerpo) {
            catalogo = c
        }
    }

    func guarda() {
        if let d = try? JSONEncoder().encode(widgets) { Almacen.defaults.set(d, forKey: Self.clave) }
    }

    func info(_ dato: String) -> DatoCatalogo {
        catalogo.first { $0.id == dato }
            ?? DatoCatalogo(id: dato, n: dato, sec: "", u: "", agg: "suma", tipo: "serie", ruta: "/", graficas: ["cifra"])
    }

    func carga() async {
        if let r = try? await API.leeOCopia("/api/series/catalogo"), let c = try? JSONDecoder().decode([DatoCatalogo].self, from: r.datos) {
            catalogo = c
        }
        await trae(todo: true)
    }

    /// Las series de los datos que usan los widgets (todas, o solo las que faltan).
    func trae(todo: Bool = false) async {
        var ids = Set(widgets.map(\.dato))
        ids.insert("habitos.dia")   // el ánimo del zorro del escenario
        let pide = Array(ids).filter { todo || series[$0] == nil }.sorted()
        guard !pide.isEmpty else { return }
        let lista = pide.joined(separator: ",").addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? ""
        if let r = try? await API.leeOCopia("/api/series?datos=" + lista),
           let x = try? JSONDecoder().decode(RespuestaSeries.self, from: r.datos) {
            for (k, v) in x.datos { series[k] = v }
        }
    }

    /// La serie de un dato suelto (la vista previa del creador), si aún no está.
    func traeDato(_ dato: String) async {
        guard series[dato] == nil else { return }
        let d = dato.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? dato
        if let r = try? await API.leeOCopia("/api/series?datos=" + d),
           let x = try? JSONDecoder().decode(RespuestaSeries.self, from: r.datos) {
            for (k, v) in x.datos { series[k] = v }
        }
    }

    // MARK: la rejilla: sin solapes; lo que choca baja y todo sube hasta donde puede

    static func choca(_ a: WidgetHub, _ b: WidgetHub) -> Bool {
        a.id != b.id && a.x < b.x + b.w && b.x < a.x + a.w && a.y < b.y + b.h && b.y < a.y + a.h
    }

    static func asienta(_ entrada: [WidgetHub], fijo: String?) -> [WidgetHub] {
        var ws = entrada
        var cambia = true
        var vueltas = 0
        while cambia && vueltas < 200 {
            cambia = false
            vueltas += 1
            let orden = ws.indices.sorted { (ws[$0].y, ws[$0].x) < (ws[$1].y, ws[$1].x) }
            for i in orden {
                for j in orden where i != j && choca(ws[i], ws[j]) {
                    let baja: Int
                    if ws[j].id == fijo { baja = i } else if ws[i].id == fijo { baja = j } else { baja = (ws[i].y, ws[i].x) > (ws[j].y, ws[j].x) ? i : j }
                    let otro = baja == i ? j : i
                    ws[baja].y = ws[otro].y + ws[otro].h
                    cambia = true
                }
            }
        }
        let subir = ws.indices.sorted { (ws[$0].y, ws[$0].x) < (ws[$1].y, ws[$1].x) }
        for i in subir where ws[i].id != fijo {
            while ws[i].y > 0 {
                ws[i].y -= 1
                let actual = ws[i]
                if ws.contains(where: { choca(actual, $0) }) { ws[i].y += 1; break }
            }
        }
        return ws
    }

    // MARK: los números de cada widget según su periodo

    static func junta(_ xs: [Double?], agg: String) -> Double? {
        let n = xs.compactMap { $0 }
        guard !n.isEmpty else { return nil }
        switch agg {
        case "suma": return n.reduce(0, +)
        case "media": return n.reduce(0, +) / Double(n.count)
        default: return n.last
        }
    }

    /// Los puntos de la gráfica: un día por punto (7 o 30), o una semana por punto en el año.
    func puntos(_ w: WidgetHub) -> [Double?] {
        guard let v = series[w.dato]?.v, !v.isEmpty else { return [] }
        let c = info(w.dato)
        if w.periodo == "anio" {
            var out: [Double?] = []
            var i = max(0, v.count - 364)
            while i < v.count {
                out.append(Self.junta(Array(v[i..<min(v.count, i + 7)]), agg: c.agg))
                i += 7
            }
            return out
        }
        return Array(v.suffix(w.periodo == "mes" ? 30 : w.periodo == "semana" ? 7 : 1))
    }

    /// La cifra del widget: lo de ahora, o el periodo junto (suma, media o último).
    func valor(_ w: WidgetHub) -> Double? {
        guard let s = series[w.dato] else { return nil }
        let c = info(w.dato)
        if w.periodo == "hoy" || c.tipo == "reparto" { return s.ahora }
        let n = w.periodo == "anio" ? 365 : w.periodo == "mes" ? 30 : 7
        return Self.junta(Array((s.v ?? []).suffix(n)), agg: c.agg)
    }

    func texto(_ dato: String, _ x: Double?) -> String {
        guard let x else { return "—" }
        switch info(dato).u {
        case "min": return x >= 60 ? "\(Int(x) / 60) h \(String(format: "%02d", Int(x.rounded()) % 60))" : "\(Int(x.rounded())) min"
        case "kg", "km": return Hub.coma(x, x < 100 ? 1 : 0)
        case "%": return "\(Int(x.rounded()))"
        default: return Hub.miles(x)
        }
    }

    func unidad(_ dato: String) -> String {
        let u = info(dato).u
        return u == "min" ? "" : u
    }

    static func nombrePeriodo(_ p: String) -> String {
        switch p {
        case "hoy": return "hoy"
        case "semana": return "7 días"
        case "mes": return "30 días"
        default: return "1 año"
        }
    }
}
