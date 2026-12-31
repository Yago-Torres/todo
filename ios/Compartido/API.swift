import Foundation

struct APIError: LocalizedError {
    let mensaje: String
    /// La petición no llegó a la app del servidor (sin red, o Cloudflare sin la Pi detrás): se puede mandar luego.
    var sinRed = false
    var errorDescription: String? { mensaje }
}

/// Peticiones nativas: el service token pasa Cloudflare Access y el bearer, la contraseña de la app.
enum API {
    static func peticion(_ ruta: String, metodo: String = "GET", json: Any? = nil) throws -> URLRequest {
        guard let claves = Almacen.claves else { throw APIError(mensaje: "Faltan las claves: abre Tom para configurarlo") }
        return try peticion(ruta, metodo: metodo, json: json, claves: claves)
    }

    static func peticion(_ ruta: String, metodo: String = "GET", json: Any? = nil, claves: Claves) throws -> URLRequest {
        guard let url = URL(string: ruta, relativeTo: Config.web)?.absoluteURL else {
            throw APIError(mensaje: "Ruta no válida: \(ruta)")
        }
        var p = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 20)
        p.httpMethod = metodo
        p.setValue(claves.cfId, forHTTPHeaderField: "CF-Access-Client-Id")
        p.setValue(claves.cfSecret, forHTTPHeaderField: "CF-Access-Client-Secret")
        p.setValue("Bearer \(claves.pass)", forHTTPHeaderField: "Authorization")
        p.setValue("application/json", forHTTPHeaderField: "Accept")
        if let json {
            p.httpBody = try JSONSerialization.data(withJSONObject: json)
            p.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        return p
    }

    @discardableResult
    static func datos(_ ruta: String, metodo: String = "GET", json: Any? = nil) async throws -> Data {
        try await manda(try peticion(ruta, metodo: metodo, json: json))
    }

    private static func manda(_ p: URLRequest) async throws -> Data {
        let resultado: (Data, URLResponse)
        do {
            resultado = try await URLSession.shared.data(for: p)
        } catch {
            let cancelada = (error as? URLError)?.code == .cancelled || error is CancellationError
            throw APIError(mensaje: "Sin conexión con el servidor: \(error.localizedDescription)", sinRed: !cancelada)
        }
        let (datos, respuesta) = resultado
        guard let http = respuesta as? HTTPURLResponse else { throw APIError(mensaje: "Respuesta rara del servidor") }
        // con un service token malo, Access redirige a su login (200 en HTML de otro host)
        if let host = http.url?.host, host != Config.web.host {
            throw APIError(mensaje: "Cloudflare Access no acepta el service token (CF-Access-Client-Id/Secret)")
        }
        guard (200..<300).contains(http.statusCode) else {
            let tipo = http.value(forHTTPHeaderField: "Content-Type") ?? ""
            throw APIError(mensaje: detalle(datos) ?? "Error \(http.statusCode) del servidor",
                           sinRed: esCaida(http.statusCode, tipo: tipo))
        }
        return datos
    }

    /// La página de error de Cloudflare o de cloudflared (no el JSON de FastAPI): la Pi no ha llegado a hacer nada.
    static func esCaida(_ codigo: Int, tipo: String) -> Bool {
        [502, 503, 504, 520, 521, 522, 523, 524, 525, 526, 527, 530].contains(codigo) && !tipo.contains("json")
    }

    /// El "detail" de FastAPI: un texto, o una lista de errores de validación.
    private static func detalle(_ datos: Data) -> String? {
        guard let objeto = try? JSONSerialization.jsonObject(with: datos) as? [String: Any],
              let d = objeto["detail"] else { return nil }
        if let s = d as? String { return s }
        if let lista = d as? [[String: Any]] {
            let textos = lista.compactMap { $0["msg"] as? String }
            if !textos.isEmpty { return textos.joined(separator: "; ") }
        }
        return String(describing: d)
    }

    static func hoy() async throws -> Hoy {
        let crudo = try await datos("/api/hoy")
        let hoy = try decodifica(crudo)
        Almacen.guardaHoy(crudo)
        return hoy
    }

    /// Para «Probar y guardar»: prueba unas claves sin guardarlas todavía.
    static func prueba(_ claves: Claves) async throws -> Hoy {
        let crudo = try await manda(try peticion("/api/hoy", claves: claves))
        return try decodifica(crudo)
    }

    private static func decodifica(_ datos: Data) throws -> Hoy {
        do {
            return try JSONDecoder().decode(Hoy.self, from: datos)
        } catch {
            throw APIError(mensaje: "No entiendo lo que devuelve /api/hoy")
        }
    }

    static func marca(habito: String, hecho: Bool, dia: String = Fecha.hoy()) async throws {
        try await datos("/api/marca", metodo: "POST", json: ["dia": dia, "id": habito, "hecho": hecho] as [String: Any])
    }

    static func tarea(_ texto: String, due: String? = nil, hora: String? = nil) async throws {
        var json: [String: Any] = ["t": texto]
        if let due { json["due"] = due }
        if let hora { json["hora"] = hora }
        try await datos("/api/tarea", metodo: "POST", json: json)
    }

    // MARK: gastos (por el proxy /api/gastos/* de todo, con las mismas claves)

    /// POST /api/gasto de gastos. `cat` es el id o el nombre («Comer fuera»); sin ella, gastos la adivina por la nota.
    /// Devuelve el texto que compone el servidor (el mismo de la notificación del atajo, con los avisos de presupuesto).
    @discardableResult
    static func apuntaGasto(importe: Double, nota: String? = nil, cat: String? = nil, src: String = "siri") async throws -> String {
        guard importe.isFinite, importe > 0 else { throw APIError(mensaje: "El importe tiene que ser mayor que cero") }
        var json: [String: Any] = ["importe": (importe * 100).rounded() / 100, "src": src]
        if let nota = nota?.trimmingCharacters(in: .whitespacesAndNewlines), !nota.isEmpty { json["nota"] = nota }
        if let cat = cat?.trimmingCharacters(in: .whitespacesAndNewlines), !cat.isEmpty { json["cat"] = cat }
        let crudo = try await datos("/api/gastos/gasto", metodo: "POST", json: json)
        let objeto = try? JSONSerialization.jsonObject(with: crudo) as? [String: Any]
        return (objeto?["texto"] as? String) ?? "Gasto apuntado"
    }

    /// Las categorías del ciclo (GET /api/gastos/resumen). Se guardan para Siri sin red.
    static func categoriasGasto() async throws -> [CategoriaGasto] {
        let crudo = try await datos("/api/gastos/resumen")
        guard let objeto = try JSONSerialization.jsonObject(with: crudo) as? [String: Any],
              let cats = objeto["cats"] as? [[String: Any]] else {
            throw APIError(mensaje: "No entiendo lo que devuelve /api/gastos/resumen")
        }
        let lista = cats.compactMap { c -> CategoriaGasto? in
            guard let id = c["id"] as? String, !id.isEmpty else { return nil }
            return CategoriaGasto(id: id, n: (c["n"] as? String) ?? id)
        }
        if let guardado = try? JSONEncoder().encode(lista) { Almacen.defaults.set(guardado, forKey: CategoriaGasto.clave) }
        return lista
    }

    // MARK: leer luego

    /// Desde la hoja de compartir: todo guarda la nota al momento y el bot la resume después (POST /api/leer/pendiente).
    @discardableResult
    static func guardaParaLeer(url: String, titulo: String? = nil) async throws -> String {
        var json: [String: Any] = ["url": url]
        if let titulo = titulo?.trimmingCharacters(in: .whitespacesAndNewlines), !titulo.isEmpty { json["titulo"] = titulo }
        let crudo = try await datos("/api/leer/pendiente", metodo: "POST", json: json)
        let objeto = try? JSONSerialization.jsonObject(with: crudo) as? [String: Any]
        return (objeto?["texto"] as? String) ?? "Guardado en Leer luego"
    }

    /// POST /api/inversiones/csv: el CSV que exporta Trade Republic, desde la hoja de compartir (04/12). El servidor lo
    /// importa en tu cartera real de invest sin repetir lo que ya estaba. Devuelve la frase para la hoja.
    static func mandaCSVTR(_ texto: String) async throws -> String {
        var p = try peticion("/api/inversiones/csv", metodo: "POST", json: ["texto": texto])
        p.timeoutInterval = 180   // invest busca el ticker de cada ISIN nuevo
        let crudo = try await manda(p)
        let o = (try? JSONSerialization.jsonObject(with: crudo) as? [String: Any]) ?? [:]
        let nuevas = o["importadas"] as? Int ?? 0, repetidas = o["repetidas"] as? Int ?? 0, sinTicker = o["sin_ticker"] as? Int ?? 0
        var frase = nuevas == 0 ? "Nada nuevo: invest ya lo tenía todo" : nuevas == 1 ? "1 operación nueva en invest" : "\(nuevas) operaciones nuevas en invest"
        if nuevas > 0 && repetidas > 0 { frase += " (\(repetidas) ya estaban)" }
        if sinTicker > 0 { frase += ". \(sinTicker) sin ticker: complétalas en invest" }
        return frase
    }

    /// POST /api/actividad/fit: un .fit del COROS desde la hoja de compartir (31/12; antes la extensión no lo entendía y
    /// decía «No encuentro ningún enlace»). El servidor la apunta con FC, parciales y mapa. Devuelve su frase.
    static func mandaFit(_ datos: Data) async throws -> String {
        var p = try peticion("/api/actividad/fit", metodo: "POST")
        p.httpBody = datos
        p.timeoutInterval = 90
        p.setValue("application/octet-stream", forHTTPHeaderField: "Content-Type")
        let crudo = try await manda(p)
        let objeto = try? JSONSerialization.jsonObject(with: crudo) as? [String: Any]
        return (objeto?["texto"] as? String) ?? "Carrera apuntada"
    }

    /// POST /api/foto: una captura o foto desde la hoja de compartir. El bot la lee como las de Telegram (ticket,
    /// captura del banco o de Trade Republic, documento) y contesta por Telegram.
    @discardableResult
    static func mandaFoto(_ datos: Data, tipo: String = "image/jpeg", pista: String? = nil) async throws -> String {
        var p = try peticion("/api/foto", metodo: "POST")
        p.httpBody = datos
        p.timeoutInterval = 90
        p.setValue(tipo, forHTTPHeaderField: "Content-Type")
        if let pista = pista?.trimmingCharacters(in: .whitespacesAndNewlines), !pista.isEmpty,
           let cod = pista.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) {
            p.setValue(String(cod.prefix(600)), forHTTPHeaderField: "X-Pista")
        }
        let crudo = try await manda(p)
        let objeto = try? JSONSerialization.jsonObject(with: crudo) as? [String: Any]
        return (objeto?["texto"] as? String) ?? "Enviada: te contesto por Telegram"
    }

    // MARK: Tom (Siri y el modo voz): el servidor devuelve el texto ya listo para leerlo en voz alta

    /// La misma conversación para Siri y el modo voz: «y el de pierna al sábado» sigue a lo de antes (10 min).
    static let convTom = "iphone"

    /// POST /api/tom: lo dicho en libre, interpretado por el bot con Claude. Tarda más que lo demás.
    static func tom(_ dicho: String, conv: String = API.convTom) async throws -> RespuestaTom {
        var p = try peticion("/api/tom", metodo: "POST", json: ["texto": dicho, "conv": conv])
        p.timeoutInterval = 60
        let crudo = try await manda(p)
        let objeto = try? JSONSerialization.jsonObject(with: crudo) as? [String: Any]
        return RespuestaTom(texto: (objeto?["texto"] as? String) ?? "Hecho",
                            confirmar: (objeto?["confirmar"] as? Bool) ?? false)
    }

    /// POST /api/mueve: el entreno sin hacer de hoy (o de `de`) al día `a` ("yyyy-MM-dd").
    static func mueveEntreno(a: String, de: String? = nil) async throws -> String {
        var json: [String: Any] = ["a": a]
        if let de { json["de"] = de }
        let crudo = try await datos("/api/mueve", metodo: "POST", json: json)
        return textoDe(crudo, "Entreno movido")
    }

    /// GET /api/toca: el entreno, lo que falta por marcar y lo que vence ese día.
    static func toca(dia: String) async throws -> String {
        let crudo = try await datos("/api/toca?dia=\(dia)")
        return textoDe(crudo, "No sé qué toca")
    }

    /// GET /api/presupuesto: lo que queda del ciclo de gastos.
    static func presupuesto() async throws -> String {
        let crudo = try await datos("/api/presupuesto")
        return textoDe(crudo, "No sé cómo va el presupuesto")
    }

    /// POST /api/salud {peso}: el peso de hoy, como el de la báscula.
    static func peso(_ kilos: Double) async throws -> String {
        guard kilos.isFinite, kilos >= 20, kilos <= 400 else { throw APIError(mensaje: "Ese peso no puede ser") }
        let json: [String: Any] = ["peso": (kilos * 10).rounded() / 10]
        let crudo = try await datos("/api/salud", metodo: "POST", json: json)
        return textoDe(crudo, "Peso apuntado")
    }

    private static func textoDe(_ crudo: Data, _ porDefecto: String) -> String {
        let objeto = try? JSONSerialization.jsonObject(with: crudo) as? [String: Any]
        return (objeto?["texto"] as? String) ?? porDefecto
    }

    static func estado() async throws -> [String: Any] {
        let crudo = try await datos("/api/state")
        guard let objeto = try JSONSerialization.jsonObject(with: crudo) as? [String: Any] else {
            throw APIError(mensaje: "No entiendo lo que devuelve /api/state")
        }
        return objeto
    }
}

struct CategoriaGasto: Codable, Hashable {
    static let clave = "categoriasGasto"

    var id: String
    var n: String

    /// Las últimas que se bajaron, para cuando no hay red.
    static var guardadas: [CategoriaGasto] {
        guard let datos = Almacen.defaults.data(forKey: clave) else { return [] }
        return (try? JSONDecoder().decode([CategoriaGasto].self, from: datos)) ?? []
    }
}

struct RespuestaTom {
    var texto: String
    /// Propone algo que reorganiza la semana: el siguiente «vale» lo aplica.
    var confirmar: Bool
}
