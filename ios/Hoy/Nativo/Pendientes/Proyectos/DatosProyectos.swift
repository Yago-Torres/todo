import Foundation
import SwiftUI
import Observation

// El planificador de proyectos (31/12; la versión 1 de las maquetas): lo de static/proyectos.html en nativo. Cada
// proyecto es una nota Planificador/X.md del vault (proyectos.py en el servidor): horizonte (ahora, este mes, futuro),
// fecha límite, notas, hitos y tareas con descripción, subtareas y estimación. Claude solo entra al empezarlo.
// Los cambios necesitan red (no van a la cola): son pocos y el servidor devuelve el proyecto entero, con ids nuevos.

struct HitoProyecto: Codable, Hashable {
    var t: String
    var dia: String
    var hecho: Bool
}

struct SubtareaProyecto: Codable, Hashable, Identifiable {
    var id: String
    var t: String
    var hecha: Bool
    var estado: String
    var min: Int
}

struct TareaProyecto: Codable, Hashable, Identifiable {
    var id: String
    var t: String
    var estado: String
    var hecha: Bool
    var min: Int
    var due: String
    var hora: String
    var avisar: Bool
    var desc: String
    var subtareas: [SubtareaProyecto]

    /// La columna del tablero: por hacer (también las bloqueadas), en curso o hecha.
    var columna: String { hecha ? "hecha" : estado == "activa" ? "activa" : "nueva" }
    var subHechas: Int { subtareas.filter(\.hecha).count }
}

struct Proyecto: Codable, Hashable, Identifiable {
    var id: String
    var nombre: String
    var horizonte: String
    var limite: String
    var creado: String
    var empezado: String
    var hechas: Int
    var total: Int
    var pct: Int
    var quedan_min: Int
    var siguiente: String
    var hito: HitoProyecto?
    var hitos: [HitoProyecto]
    var abrir: String
    // solo al pedir uno (GET /api/proyecto)
    var notas: String?
    var tareas: [TareaProyecto]?

    /// Este mes o futuro y sin pulsar «Empezar»: Claude aún no ha entrado.
    var sinEmpezar: Bool { empezado.isEmpty && horizonte != "ahora" }
}

struct ListaProyectos: Codable {
    var proyectos: [Proyecto]
}

/// La propuesta de Claude para empezar un proyecto; `si` es lo que Yago deja marcado.
struct PlanProyecto: Codable {
    var tareas: [PlanTarea]
    var hitos: [PlanHito]
}

struct PlanTarea: Codable, Identifiable {
    var id = UUID()
    var t: String
    var desc: String
    var min: Int
    var subtareas: [String]
    var si = true
    private enum CodingKeys: String, CodingKey { case t, desc, min, subtareas }
}

struct PlanHito: Codable, Identifiable {
    var id = UUID()
    var t: String
    var dia: String
    var si = true
    private enum CodingKeys: String, CodingKey { case t, dia }
}

enum Horizonte {
    static let todos = ["ahora", "mes", "futuro"]
    static func nombre(_ h: String) -> String { ["ahora": "Ahora", "mes": "Este mes", "futuro": "Futuro"][h] ?? "Futuro" }
}

/// «45 min», «1 h 30», «2 h».
func duracionProyecto(_ m: Int) -> String {
    guard m > 0 else { return "" }
    let h = m / 60, r = m % 60
    return h == 0 ? "\(r) min" : r == 0 ? "\(h) h" : "\(h) h \(String(format: "%02d", r))"
}

/// «1h30», «45m», «2h» (lo que se escribe en el campo y en el vault).
func estimacionProyecto(_ m: Int) -> String {
    guard m > 0 else { return "" }
    let h = m / 60, r = m % 60
    return h == 0 ? "\(r)m" : r == 0 ? "\(h)h" : "\(h)h\(String(format: "%02d", r))"
}

/// Al revés: «1h30» → 90, «45m» o «45» → 45, «2h» → 120, «1,5h» → 90; vacío → 0; lo que no se entiende → nil.
func minutosProyecto(_ s: String) -> Int? {
    let t = s.lowercased().replacingOccurrences(of: " ", with: "").replacingOccurrences(of: ",", with: ".")
    if t.isEmpty { return 0 }
    if let r = t.range(of: "h") {
        let horas = Double(t[..<r.lowerBound]) ?? -1
        var resto = String(t[r.upperBound...])
        if resto.hasSuffix("m") { resto.removeLast() }
        let mins = resto.isEmpty ? 0 : (Int(resto) ?? -1)
        guard horas >= 0, mins >= 0 else { return nil }
        return Int((horas * 60).rounded()) + mins
    }
    var m = t
    if m.hasSuffix("min") { m.removeLast(3) } else if m.hasSuffix("m") { m.removeLast() }
    return Int(m)
}

@MainActor @Observable
final class DatosProyectos {
    static let shared = DatosProyectos()

    private(set) var lista: [Proyecto] = []
    private(set) var cargado = false
    private(set) var copia: Date?
    private(set) var error: String?
    /// El que está abierto, con sus tareas y notas.
    var abierto: Proyecto?
    var aviso: AvisoTom?
    private(set) var ocupado = false

    private static let ruta = "/api/proyectos"

    init() {
        if let r = Local.lee(Local.clave("GET", Self.ruta)),
           let l = try? JSONDecoder().decode(ListaProyectos.self, from: r.cuerpo) {
            lista = l.proyectos
            cargado = true
        }
    }

    static func rutaDe(_ id: String) -> String {
        var permitidos = CharacterSet.urlQueryAllowed
        permitidos.remove(charactersIn: "&+=?#")
        return "/api/proyecto?id=" + (id.addingPercentEncoding(withAllowedCharacters: permitidos) ?? id)
    }

    func de(_ horizonte: String) -> [Proyecto] { lista.filter { $0.horizonte == horizonte } }

    func carga() async {
        do {
            let (crudo, fecha) = try await API.leeOCopia(Self.ruta)
            let l = try JSONDecoder().decode(ListaProyectos.self, from: crudo)
            withAnimation(Tema.Muelle.pantalla) { lista = l.proyectos }
            copia = fecha
            error = nil
            cargado = true
            if let a = abierto, !l.proyectos.contains(where: { $0.id == a.id }) { abierto = nil }
        } catch {
            self.error = error.localizedDescription
        }
    }

    func abre(_ id: String) async {
        if abierto?.id != id { abierto = lista.first { $0.id == id } }   // lo de la lista, al momento; luego el resto
        do {
            let (crudo, _) = try await API.leeOCopia(Self.rutaDe(id))
            let p = try JSONDecoder().decode(Proyecto.self, from: crudo)
            pon(p)
        } catch {
            avisa(error.localizedDescription, error: true)
        }
    }

    func recargaAbierto() async {
        if let id = abierto?.id { await abre(id) }
    }

    private func pon(_ p: Proyecto) {
        withAnimation(Tema.Muelle.pantalla) {
            abierto = p
            if let i = lista.firstIndex(where: { $0.id == p.id }) {
                var resumen = p
                resumen.notas = nil
                resumen.tareas = nil
                lista[i] = resumen
            }
        }
    }

    func avisa(_ texto: String, error: Bool = false, deshacer: (@MainActor () async -> Void)? = nil) {
        aviso = AvisoTom(texto: texto, error: error, deshacer: deshacer)
        AccessibilityNotification.Announcement(texto).post()
        if error { Haptica.shared.toca(.error) }
    }

    /// Un POST que devuelve el proyecto entero (casi todos): lo pone como abierto y al día en la lista.
    @discardableResult
    private func manda(_ ruta: String, _ json: [String: Any]) async -> Proyecto? {
        ocupado = true
        defer { ocupado = false }
        do {
            let crudo = try await API.datos(ruta, metodo: "POST", json: json)
            let p = try JSONDecoder().decode(Proyecto.self, from: crudo)
            pon(p)
            return p
        } catch {
            avisa(error.localizedDescription, error: true)
            return nil
        }
    }

    private func crudo(_ ruta: String, _ json: [String: Any]) async -> [String: Any]? {
        do {
            let d = try await API.datos(ruta, metodo: "POST", json: json)
            return (try? JSONSerialization.jsonObject(with: d) as? [String: Any]) ?? [:]
        } catch {
            avisa(error.localizedDescription, error: true)
            return nil
        }
    }

    // MARK: el proyecto

    func crea(nombre: String, horizonte: String, limite: String?, notas: String) async -> Proyecto? {
        guard let p = await manda("/api/proyecto", ["nombre": nombre, "horizonte": horizonte, "limite": limite ?? "", "notas": notas]) else { return nil }
        await carga()
        return p
    }

    func edita(_ campos: [String: Any]) async {
        guard let a = abierto else { return }
        var json = campos
        json["id"] = a.id
        if await manda("/api/proyecto/edita", json) != nil, campos["nombre"] != nil || campos["horizonte"] != nil || campos["limite"] != nil {
            await carga()
        }
    }

    func ponHitos(_ hitos: [HitoProyecto]) async {
        guard let a = abierto else { return }
        await manda("/api/proyecto/hitos", ["id": a.id, "hitos": hitos.map { ["t": $0.t, "dia": $0.dia, "hecho": $0.hecho] }])
    }

    func archiva() async {
        guard let a = abierto else { return }
        guard await crudo("/api/proyecto/archiva", ["id": a.id]) != nil else { return }
        abierto = nil
        await carga()
        avisa("«\(a.nombre)» archivado") { [weak self] in
            _ = await self?.crudo("/api/proyecto/archiva", ["id": a.id, "volver": true])
            await self?.carga()
        }
    }

    // MARK: las tareas

    func nuevaTarea(_ t: String, padre: String? = nil) async {
        guard let a = abierto else { return }
        var json: [String: Any] = ["id": a.id, "t": t]
        if let padre { json["padre"] = padre }
        await manda("/api/proyecto/tarea", json)
    }

    /// Solo lo que llegue (nil = no se toca).
    func editaTarea(_ id: String, t: String? = nil, desc: String? = nil, min: Int? = nil, due: String? = nil) async {
        guard let a = abierto else { return }
        var json: [String: Any] = ["id": a.id, "tarea": id]
        if let t { json["t"] = t }
        if let desc { json["desc"] = desc }
        if let min { json["min"] = min }
        if let due { json["due"] = due }
        guard json.count > 2 else { return }
        await manda("/api/proyecto/tarea/edita", json)
    }

    func estado(_ id: String, _ e: String) async {
        guard await crudo("/api/tarea/estado", ["id": id, "estado": e]) != nil else { return }
        Haptica.shared.toca(.marcar)
        await recargaAbierto()
    }

    func marcaSubtarea(_ s: SubtareaProyecto) async {
        guard await crudo("/api/tarea/hecha", ["id": s.id, "hecha": !s.hecha]) != nil else { return }
        Haptica.shared.toca(.marcar)
        await recargaAbierto()
    }

    func borraSubtarea(_ s: SubtareaProyecto) async {
        guard let r = await crudo("/api/tarea/borra", ["id": s.id]) else { return }
        await recargaAbierto()
        avisa("Subtarea borrada") { [weak self] in
            _ = await self?.crudo("/api/tarea/restaura", r)
            await self?.recargaAbierto()
        }
    }

    func borraTarea(_ t: TareaProyecto) async {
        guard let a = abierto, let r = await crudo("/api/proyecto/tarea/borra", ["id": a.id, "tarea": t.id]) else { return }
        await recargaAbierto()
        avisa("Tarea borrada") { [weak self] in
            if let p = await self?.crudo("/api/proyecto/tarea/restaura", r), !p.isEmpty { await self?.recargaAbierto() }
        }
    }

    // MARK: empezar, con Claude

    /// La propuesta de Claude (no escribe nada). Tarda ~20–60 s: con su propio tiempo de espera, no el de 20 s.
    func propuesta(cambio: String = "", previa: PlanProyecto? = nil) async throws -> PlanProyecto {
        guard let a = abierto else { throw APIError(mensaje: "No hay proyecto abierto") }
        var json: [String: Any] = ["id": a.id, "cambio": cambio]
        if let previa, let d = try? JSONEncoder().encode(previa), let o = try? JSONSerialization.jsonObject(with: d) {
            json["previa"] = o
        }
        var p = try API.peticion("/api/proyecto/propuesta", metodo: "POST", json: json)
        p.timeoutInterval = 200
        let resultado: (Data, URLResponse)
        do {
            resultado = try await URLSession.shared.data(for: p)
        } catch {
            throw APIError(mensaje: "Sin conexión con el servidor: \(error.localizedDescription)", sinRed: true)
        }
        let (datos, respuesta) = resultado
        let codigo = (respuesta as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(codigo) else {
            let detalle = (try? JSONSerialization.jsonObject(with: datos) as? [String: Any])?["detail"] as? String
            throw APIError(mensaje: detalle ?? "Error \(codigo) del servidor")
        }
        return try JSONDecoder().decode(PlanProyecto.self, from: datos)
    }

    /// A Ahora; con plan, escribe sus tareas (con descripción, estimación y subtareas) y añade sus hitos.
    func empieza(_ plan: PlanProyecto?) async -> Bool {
        guard let a = abierto else { return false }
        var json: [String: Any] = ["id": a.id]
        if let plan {
            json["plan"] = [
                "tareas": plan.tareas.filter(\.si).map { ["t": $0.t, "desc": $0.desc, "min": $0.min, "subtareas": $0.subtareas] },
                "hitos": plan.hitos.filter(\.si).map { ["t": $0.t, "dia": $0.dia] },
            ]
        }
        guard await manda("/api/proyecto/empieza", json) != nil else { return false }
        await carga()
        return true
    }
}
