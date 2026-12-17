import Foundation
import SwiftUI
import Observation
import UIKit

// Inversiones (lo de static/inversiones.html, inversiones.py del servidor): las operaciones de tu cartera real de invest
// (01/12: se apuntan allí), los precios de Yahoo ya en euros y la review del domingo. El servidor hace todas las cuentas
// (FIFO, la serie frente a la referencia, la proyección): aquí solo se pinta GET /api/inversiones.

/// El perfil de riesgo del comité de invest (se guarda allí): tolerancia 1-5, años, caída y máximo por empresa (fracciones).
struct RiesgoInv: Codable, Equatable {
    var nivel: Int
    var horizonte: Int
    var caida: Double
    var maxEmpresa: Double

    enum CodingKeys: String, CodingKey {
        case nivel, horizonte, caida
        case maxEmpresa = "max_empresa"
    }
}

/// De qué cartera de invest salen las operaciones (nil: sin sincronizar).
struct InvestInv: Decodable, Hashable {
    var ok: Bool
    var id: String?
    var nombre: String?
    var operaciones: Int?
    var error: String?
}

struct PerfilInv: Codable, Equatable {
    var edad: Int?
    var horizonte = ""
    var objetivo = ""
    var aportacion: Double = 0
    var estable: Bool?
    var emergencia = ""
    var tolerancia = ""
    var caida = ""
    var broker = ""
    var referencia = "VWCE.DE"
    var notas = ""
    var regimen: String? = "comun"          // comun | foral (Navarra o País Vasco)
    var perdidasPrevias: Double?            // pérdidas de años anteriores sin compensar
    var intereses: [String: Double]?        // intereses de la cuenta por año («2026»: 31,2)
    var noMires: Bool?                      // las cifras de la cartera solo el día de mirar
    var diaMirar: Int?                      // 0 lunes … 6 domingo
    var multas: MultasConfInv?              // hábitos sin hacer: en Hoy, fallos del mes
    var riesgo: RiesgoInv?                  // el de invest, si está sincronizada

    enum CodingKeys: String, CodingKey {
        case edad, horizonte, objetivo, aportacion, estable, emergencia, tolerancia, caida, broker, referencia, notas, regimen, intereses, multas, riesgo
        case perdidasPrevias = "perdidas_previas"
        case noMires = "no_mires"
        case diaMirar = "dia_mirar"
    }
}

struct ActivoInv: Codable, Identifiable, Hashable {
    var id: String
    var nombre: String
    var isin: String
    var simbolo: String
    var tipo: String
    var divisa: String
    var ter: Double?
    var papel: String
    var invest: String?     // su símbolo en invest (para abrir su ficha)
}

struct OperacionInv: Codable, Identifiable, Hashable {
    var id: String
    var fecha: String
    var activo: String
    var tipo: String        // compra | venta | dividendo (precio = importe neto, cantidad 0)
    var cantidad: Double
    var precio: Double
    var comision: Double
    var nota: String
    var src: String?        // «invest» (de tu cartera real) o provisional de aquí (plan, foto del bot)

    /// Lo que sale (compra, negativo) o entra (venta, dividendo) en la cuenta.
    var total: Double {
        switch tipo {
        case "compra": return -(cantidad * precio + comision)
        case "venta": return cantidad * precio - comision
        default: return precio
        }
    }
}

struct PosicionInv: Decodable, Identifiable, Hashable {
    var id: String
    var nombre: String
    var isin: String
    var simbolo: String
    var tipo: String
    var ter: Double?
    var papel: String
    var cantidad: Double
    var coste: Double
    var costeMedio: Double?
    var precio: Double?
    var valor: Double?
    var latente: Double?
    var rent: Double?
    var dia: Double?
    var realizado: Double
    var dividendos: Double
    var comisiones: Double
    var peso: Double
    var precioHora: String?
    var invest: String?

    enum CodingKeys: String, CodingKey {
        case id, nombre, isin, simbolo, tipo, ter, papel, cantidad, coste, precio, valor, latente, rent, dia, realizado,
             dividendos, comisiones, peso, invest
        case costeMedio = "coste_medio"
        case precioHora = "precio_hora"
    }
}

struct TotalInv: Decodable, Hashable {
    var valor: Double
    var coste: Double
    var latente: Double
    var rent: Double?
    var realizado: Double
    var dividendos: Double
    var comisiones: Double
    var terMedio: Double
    var dia: Double
    /// Lo ganado o perdido de verdad, con lo ya vendido y los dividendos (17/12); el % es sobre todo lo comprado.
    /// Opcionales: un servidor de antes no los manda (entonces se enseña la latente).
    var resultado: Double?
    var resultadoPct: Double?

    enum CodingKeys: String, CodingKey {
        case valor, coste, latente, rent, realizado, dividendos, comisiones, dia, resultado
        case terMedio = "ter_medio"
        case resultadoPct = "resultado_pct"
    }
}

struct PuntoSerieInv: Decodable, Hashable {
    var dia: String
    var valor: Double
    var metido: Double
    var referencia: Double?
}

struct ProyeccionInv: Decodable, Hashable {
    var tasa: Double?
    var anios: [Double]
}

struct ReferenciaInv: Decodable, Hashable {
    var simbolo: String
    var nombre: String?
}

// Impuestos (fiscal() de inversiones.py): opcionales para que una copia guardada de antes siga leyéndose.
struct VentaFiscalInv: Decodable, Hashable {
    var fecha: String
    var activo: String
    var nombre: String
    var isin: String
    var cantidad: Double
    var compra: String?
    var compraHasta: String?
    var adquisicion: Double
    var transmision: Double
    var resultado: Double
    var diferida: Bool

    enum CodingKeys: String, CodingKey {
        case fecha, activo, nombre, isin, cantidad, compra, adquisicion, transmision, resultado, diferida
        case compraHasta = "compra_hasta"
    }
}

struct RentaInv: Decodable, Hashable {
    var base: Double
    var cuota: Double
    var pendientes: Double
    var marginal: Double
}

struct PosFiscalInv: Decodable, Hashable, Identifiable {
    var id: String
    var nombre: String
    var valor: Double
    var latente: Double
    var impuesto: Double
    var neto: Double
    var reciente: Bool
}

struct SiVendesInv: Decodable, Hashable {
    var posiciones: [PosFiscalInv]
    var valor: Double
    var latente: Double
    var impuesto: Double
    var neto: Double
    var gananciaNeta: Double
    var tipo: Double

    enum CodingKeys: String, CodingKey {
        case posiciones, valor, latente, impuesto, neto, tipo
        case gananciaNeta = "ganancia_neta"
    }
}

struct FiscalInv: Decodable, Hashable {
    var anio: Int
    var regimen: String
    var ventas: [VentaFiscalInv]
    var ganancias: Double
    var dividendos: Double
    var renta: RentaInv
    var siVendes: SiVendesInv
    var consejos: [String]

    enum CodingKeys: String, CodingKey {
        case anio, regimen, ventas, ganancias, dividendos, renta, consejos
        case siVendes = "si_vendes"
    }
}

struct LineaDeclaracionInv: Decodable, Hashable {
    var que: String
    var importe: Double
    var donde: String
}

/// La declaración en la que hay que estar (enero-junio, la del año pasado; julio-diciembre, la de este).
struct DeclaracionInv: Decodable, Hashable {
    var ejercicio: Int
    var estado: String
    var obligado: String
    var lineas: [LineaDeclaracionInv]
    var pasos: [String]
    var avisos: [String]
    var cuota: Double
    var base: Double
    var ventas: [VentaFiscalInv]?           // solo si es la del año pasado (las de este año están en fiscal)
}

struct InformeInv: Decodable {
    var perfil: PerfilInv
    var activos: [ActivoInv]
    var operaciones: [OperacionInv]
    var posiciones: [PosicionInv]
    var total: TotalInv
    var reparto: [String: Double]
    var serie: [PuntoSerieInv]
    var historicos: [String: [String: Double]]
    var referencia: ReferenciaInv
    var proyeccion: [String: ProyeccionInv]
    var stress: [String: Double]
    var reviews: [String]
    var fiscal: FiscalInv?
    var declaracion: DeclaracionInv?
    var planes: [PlanInv]?
    var alertas: [AlertaInv]?
    var leccion: LeccionInv?
    /// false con «no mires» fuera del día de mirar (las cifras se tapan)
    var mirar: Bool?
    var invest: InvestInv?
    var patrimonio: PatrimonioInv?          // los bancos (Enable Banking) + la cartera; nil sin ninguno conectado

    /// Sincronizada con la cartera real de invest (el perfil de riesgo y la referencia vienen de allí).
    var sincronizada: Bool { invest?.ok == true }

    /// Lo que tienes ahora, de más a menos valor.
    var abiertas: [PosicionInv] {
        posiciones.filter { $0.cantidad > 0 }.sorted { ($0.valor ?? 0) > ($1.valor ?? 0) }
    }

    /// Lo que ya vendiste del todo y dejó ganancia o pérdida (también cuenta en la ganancia total).
    var vendidas: [PosicionInv] {
        posiciones.filter { $0.cantidad <= 0 && ($0.realizado != 0 || $0.dividendos != 0) }
    }

    func activo(_ id: String) -> ActivoInv? { activos.first { $0.id == id } }
}

private struct TextoReview: Decodable { var fecha: String; var texto: String }
private struct ResultadoPrecios: Decodable { var fallos: [String] }

/// Cifras de dinero como en la web: «1.234,56 €», «+52,16 €», «+25,82 %».
enum DineroES {
    static func eur(_ x: Double?, _ decimales: Int = 2) -> String {
        guard let x, x.isFinite else { return "—" }
        let f = NumberFormatter()
        f.locale = FechasES.locale
        f.numberStyle = .currency
        f.currencyCode = "EUR"
        f.minimumFractionDigits = decimales
        f.maximumFractionDigits = decimales
        return f.string(from: NSNumber(value: x)) ?? "\(FechasES.coma(x, decimales)) €"
    }

    /// Precios de una participación: con 4 decimales si vale menos de 10 €.
    static func precio(_ x: Double?) -> String { eur(x, (x ?? 10) < 10 ? 4 : 2) }

    static func signo(_ x: Double?) -> String {
        guard let x else { return "—" }
        return (x > 0 ? "+" : "") + eur(x)
    }

    static func pct(_ x: Double?) -> String {
        guard let x, x.isFinite else { return "—" }
        return (x > 0 ? "+" : "") + FechasES.coma(x, 2) + " %"
    }

    /// Para los ejes: «250 €», «12 k€».
    static func corto(_ x: Double) -> String {
        abs(x) >= 10_000 ? "\(Int((x / 1000).rounded())) k€" : "\(FechasES.miles(x)) €"
    }

    static func color(_ x: Double?) -> Color {
        guard let x, x != 0 else { return Tema.texto }
        return x > 0 ? Tema.acento : Tema.peligro
    }

    /// «1.234,56» y «1234.56» valen igual: con coma, los puntos son de miles.
    static func numero(_ s: String) -> Double? {
        var t = s.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: " ", with: "").replacingOccurrences(of: "€", with: "")
        if t.contains(",") {
            t = t.replacingOccurrences(of: ".", with: "").replacingOccurrences(of: ",", with: ".")
        }
        guard let n = Double(t), n.isFinite else { return nil }
        return n
    }

    /// Para rellenar un campo: «3,25» sin ceros de más.
    static func campo(_ x: Double?) -> String {
        guard let x, x != 0 else { return "" }
        var s = String(format: "%.6f", x)
        while s.hasSuffix("0") { s.removeLast() }
        if s.hasSuffix(".") { s.removeLast() }
        return s.replacingOccurrences(of: ".", with: ",")
    }
}

/// Los colores de las series de la web (--serie-1…8 de calma.css): una posición tiene el mismo color en las dos.
enum ColoresInv {
    static let serie: [Color] = ["#2a78d6", "#eb6834", "#1baf7a", "#eda100", "#e87ba4", "#008300", "#6250d6", "#e34948"]
        .map { Color(uiColor: UIColor(hex: $0)) }

    static func de(_ i: Int) -> Color { serie[((i % serie.count) + serie.count) % serie.count] }

    static let tipos: [String: String] = ["etf": "ETF", "fondo": "Fondo", "accion": "Acción", "cripto": "Cripto",
                                          "bono": "Renta fija", "liquidez": "Liquidez", "otro": "Otro"]
    static let ordenTipos = ["etf", "fondo", "accion", "cripto", "bono", "liquidez", "otro"]
}

@MainActor @Observable
final class DatosInversiones {
    static let shared = DatosInversiones()

    private(set) var inf: InformeInv?
    private(set) var copia: Date?
    private(set) var cargando = false
    private(set) var error: String?
    var aviso: AvisoTom?
    /// La review que hay que enseñar (un enlace «?review=fecha» o la que se ha tocado).
    var reviewElegida: String?
    private(set) var textos: [String: String] = [:]

    static let ruta = "/api/inversiones"

    init() {
        if let r = Local.lee(Local.clave("GET", Self.ruta)), let i = try? JSONDecoder().decode(InformeInv.self, from: r.cuerpo) {
            inf = i
        }
    }

    func carga() async {
        guard !cargando else { return }
        cargando = true
        defer { cargando = false }
        do {
            let (crudo, fecha) = try await API.leeOCopia(Self.ruta)
            let nuevo = try JSONDecoder().decode(InformeInv.self, from: crudo)
            withAnimation(Tema.Muelle.pantalla) { inf = nuevo }
            copia = fecha
            if fecha == nil { Task { await AvisosInversiones.programa(nuevo) } }
            error = nil
        } catch let e as DecodingError {
            error = "No entiendo lo que devuelve /api/inversiones (\(e.localizedDescription))"
        } catch {
            self.error = error.localizedDescription
        }
    }

    func avisa(_ texto: String, error: Bool = false, deshacer: (@MainActor () async -> Void)? = nil) {
        aviso = AvisoTom(texto: texto, error: error, deshacer: deshacer)
        AccessibilityNotification.Announcement(texto).post()
        if error { Haptica.shared.toca(.error) }
    }

    func quitaAviso() { aviso = nil }

    func actualizaPrecios() async {
        do {
            let r = try await API.datos("/api/inversiones/precios", metodo: "POST", json: [String: Any]())
            let res = try JSONDecoder().decode(ResultadoPrecios.self, from: r)
            await carga()
            if !res.fallos.isEmpty {
                let nombres = res.fallos.map { $0.components(separatedBy: ":").first ?? $0 }.joined(separator: ", ")
                avisa("No se ha podido con: \(nombres)", error: true)
            } else {
                avisa("Precios al día")
            }
        } catch {
            avisa("No se ha podido: \(error.localizedDescription)", error: true)
        }
    }

    // MARK: perfil

    func guardaPerfil(_ p: PerfilInv) async -> Bool {
        var cuerpo: [String: Any] = [
            "edad": p.edad.map { $0 as Any } ?? NSNull(), "horizonte": p.horizonte, "objetivo": p.objetivo,
            "aportacion": p.aportacion, "estable": p.estable.map { $0 as Any } ?? NSNull(), "emergencia": p.emergencia,
            "tolerancia": p.tolerancia, "caida": p.caida, "broker": p.broker, "referencia": p.referencia, "notas": p.notas,
            "regimen": p.regimen ?? "comun", "perdidas_previas": p.perdidasPrevias ?? 0, "intereses": p.intereses ?? [:],
        ]
        let sinc = inf?.sincronizada == true
        if sinc, let r = p.riesgo {   // tolerancia, horizonte, caída y referencia: los de invest
            for k in ["horizonte", "tolerancia", "caida", "referencia"] { cuerpo[k] = nil }
            if r != inf?.perfil.riesgo {
                cuerpo["riesgo"] = ["nivel": r.nivel, "horizonte": r.horizonte, "caida": r.caida, "max_empresa": r.maxEmpresa]
            }
        }
        let cambiaReferencia = !sinc && p.referencia.uppercased() != inf?.perfil.referencia
        do {
            _ = try await API.datos("/api/inversiones/perfil", metodo: "POST", json: cuerpo)
            if cambiaReferencia {   // sin los precios de la referencia nueva no hay comparación
                _ = try? await API.datos("/api/inversiones/precios", metodo: "POST", json: [String: Any]())
            }
            avisa("Perfil guardado")
            await carga()
            return true
        } catch {
            avisa("No se ha guardado: \(error.localizedDescription)", error: true)
            return false
        }
    }

    // MARK: reviews

    /// El Markdown de una review (también sin red, si ya se leyó alguna vez).
    func review(_ fecha: String) async -> String? {
        if let t = textos[fecha] { return t }
        do {
            let (crudo, _) = try await API.leeOCopia("/api/inversiones/review/\(fecha)")
            let t = try JSONDecoder().decode(TextoReview.self, from: crudo).texto
            textos[fecha] = t
            return t
        } catch {
            return nil
        }
    }
}
