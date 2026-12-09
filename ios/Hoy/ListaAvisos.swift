import Foundation
import UserNotifications
import WidgetKit

/// La mañana y el cierre del día (Yago, 09/12: «hábitos con un checklist en notificación de Tom, mensaje de mañana
/// también de Tom», sin Telegram). Los dos son avisos locales con lo que dice /api/manana (diario.py en la Pi):
/// - **Mañana** (7:30): el tiempo, los hábitos del día, lo primero de la agenda y las tareas que vencen.
/// - **Cierre** (a la hora de la «última llamada» de rachas, 21:30 por defecto): lo que falta y «¿Qué ha sido lo mejor
///   de hoy?», que se contesta escribiendo en el propio aviso y va al diario del vault (POST /api/diario/mejor).
/// La lista: cada hábito es un botón «✓ nombre» (iOS garantiza cuatro botones; el cierre usa uno para escribir). Al
/// tocar uno se marca sin abrir la app y el aviso vuelve enseguida, sin sonido, con los que quedan: una lista que se va
/// tachando. Los nombres de los botones van en la categoría, así que cada lista lleva la suya («lista.<hash>»).
enum ListaAvisos {
    static let horaManana = 7 * 60 + 30
    private static let accionHabito = "lista.h"      // + índice
    private static let accionMejor = "lista.mejor"
    private static let maxBotones = 4

    /// La hora del cierre: la misma que la última llamada de rachas, para que la noche sea un solo aviso.
    static var horaCierre: Int { (Almacen.defaults.object(forKey: AvisosRacha.claveNoche) as? Int) ?? AvisosRacha.nochePorDefecto }

    private struct Dia {
        var dia: String
        var titulo: String
        var cuerpo: String
        var habitos: [(id: String, n: String)]
    }

    private static func lee(_ dia: String) async -> Dia? {
        guard let crudo = try? await API.leeOCopia("/api/manana?dia=\(dia)").datos,
              let o = (try? JSONSerialization.jsonObject(with: crudo)) as? [String: Any],
              (o["dia"] as? String) == dia else { return nil }
        let hs = ((o["habitos"] as? [[String: Any]]) ?? []).compactMap { h -> (id: String, n: String)? in
            guard let id = h["id"] as? String else { return nil }
            return (id, (h["n"] as? String) ?? id)
        }
        return Dia(dia: dia, titulo: (o["titulo"] as? String) ?? "Buenos días", cuerpo: (o["cuerpo"] as? String) ?? "", habitos: hs)
    }

    /// Los avisos de hoy (lo que no haya pasado) y de mañana, y las categorías de sus botones.
    static func avisos(cal: Calendar, hoy0: Date) async -> (avisos: [UNNotificationRequest], categorias: [UNNotificationCategory]) {
        var out: [UNNotificationRequest] = []
        var cats: [UNNotificationCategory] = []
        for i in 0..<2 {
            guard let dia = cal.date(byAdding: .day, value: i, to: hoy0), let d = await lee(Fecha.dia(dia)) else { continue }
            for (tipo, minuto) in [("manana", horaManana), ("cierre", horaCierre)] {
                guard let cuando = cal.date(bySettingHour: minuto / 60, minute: minuto % 60, second: 0, of: dia), cuando > Date() else { continue }
                let (c, cat) = contenido(tipo: tipo, dia: d.dia, titulo: tipo == "manana" ? d.titulo : "Cierre del día",
                                         cuerpo: tipo == "manana" ? d.cuerpo : nil, habitos: d.habitos, sonido: true)
                cats.append(cat)
                let comp = cal.dateComponents([.year, .month, .day, .hour, .minute], from: cuando)
                out.append(UNNotificationRequest(identifier: "hoy.\(d.dia).\(tipo)", content: c,
                                                 trigger: UNCalendarNotificationTrigger(dateMatching: comp, repeats: false)))
            }
        }
        return (out, cats)
    }

    private static func textoCierre(_ habitos: [(id: String, n: String)]) -> String {
        let falta = habitos.isEmpty ? "Todo hecho hoy." : "Te falta: \(habitos.map(\.n).joined(separator: ", "))."
        return falta + " ¿Qué ha sido lo mejor de hoy?"
    }

    /// El contenido de un aviso con su lista y la categoría con sus botones. `cuerpo` nil: el del cierre.
    private static func contenido(tipo: String, dia: String, titulo: String, cuerpo: String?, habitos: [(id: String, n: String)],
                                  sonido: Bool) -> (UNMutableNotificationContent, UNNotificationCategory) {
        let mejor = tipo == "cierre"
        let botones = Array(habitos.prefix(mejor ? maxBotones - 1 : maxBotones))
        var acciones = botones.enumerated().map { i, h in
            UNNotificationAction(identifier: "\(accionHabito)\(i)", title: "✓ \(h.n)", options: [])
        }
        if mejor {
            acciones.append(UNTextInputNotificationAction(identifier: accionMejor, title: "Lo mejor de hoy…", options: [],
                                                          textInputButtonTitle: "Guardar", textInputPlaceholder: "Lo mejor de hoy ha sido…"))
        }
        let firma = (botones.map(\.n) + [mejor ? "+mejor" : ""]).joined(separator: "|")
        var h: UInt64 = 5381   // djb2: hashValue cambia en cada arranque
        for b in firma.utf8 { h = (h &* 33) &+ UInt64(b) }
        let catId = "lista.\(String(h, radix: 36))"
        let cat = UNNotificationCategory(identifier: catId, actions: acciones, intentIdentifiers: [], options: [])
        let c = UNMutableNotificationContent()
        c.title = titulo
        c.body = cuerpo ?? textoCierre(habitos)
        if sonido { c.sound = .default }
        c.threadIdentifier = "lista"
        c.categoryIdentifier = catId
        c.userInfo = ["ruta": "/", "dia": dia, "tipo": tipo, "titulo": titulo,
                      "habitos": habitos.map(\.id), "nombres": habitos.map(\.n), "botones": botones.map(\.id)]
        return (c, cat)
    }

    /// Pone las categorías nuevas sin quitar las de los avisos que siguen en pantalla (sus botones dejarían de salir).
    static func registra(_ nuevas: [UNNotificationCategory]) async {
        let centro = UNUserNotificationCenter.current()
        let enPantalla = Set(await centro.deliveredNotifications().map(\.request.content.categoryIdentifier))
        let nuevasIds = Set(nuevas.map(\.identifier))
        let viejas = await centro.notificationCategories()
            .filter { !$0.identifier.hasPrefix("lista.") || (enPantalla.contains($0.identifier) && !nuevasIds.contains($0.identifier)) }
        centro.setNotificationCategories(viejas.union(nuevas))
    }

    // MARK: botones

    /// Si el toque es de una lista, lo resuelve sin abrir la app y devuelve true.
    static func atiende(_ respuesta: UNNotificationResponse, _ fin: @escaping () -> Void) -> Bool {
        let accion = respuesta.actionIdentifier
        let info = respuesta.notification.request.content.userInfo
        guard accion.hasPrefix(accionHabito) || accion == accionMejor, let tipo = info["tipo"] as? String else { return false }
        let dia = info["dia"] as? String ?? Fecha.hoy()
        let ids = info["habitos"] as? [String] ?? []
        let nombres = info["nombres"] as? [String] ?? []
        let botones = info["botones"] as? [String] ?? []
        let titulo = info["titulo"] as? String ?? respuesta.notification.request.content.title
        Task {
            do {
                if accion == accionMejor, let texto = (respuesta as? UNTextInputNotificationResponse)?.userText,
                   !texto.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    _ = try await API.escribeOEncola("/api/diario/mejor", json: ["dia": dia, "texto": texto])
                } else if let i = Int(accion.dropFirst(accionHabito.count)), i < botones.count {
                    let id = botones[i]
                    try await API.marcaOEncola(habito: id, hecho: true, dia: dia)
                    // vuelve, sin sonido, con lo que queda
                    let quedan = zip(ids, nombres).filter { $0.0 != id }.map { (id: $0.0, n: $0.1) }
                    if !quedan.isEmpty || tipo == "cierre" {
                        let cuerpo = tipo == "manana" ? "Te falta: \(quedan.map(\.n).joined(separator: ", "))." : nil
                        let (c, cat) = contenido(tipo: tipo, dia: dia, titulo: titulo, cuerpo: cuerpo, habitos: quedan, sonido: false)
                        await registra([cat])
                        try? await UNUserNotificationCenter.current().add(
                            UNNotificationRequest(identifier: respuesta.notification.request.identifier, content: c, trigger: nil))
                    }
                    await Avisos.programa()   // el cierre de esta noche ya no lo pide
                    WidgetCenter.shared.reloadAllTimelines()
                }
            } catch {
                let c = UNMutableNotificationContent()
                c.title = "No se ha podido guardar"
                c.body = error.localizedDescription
                try? await UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: "hoy.lista.error", content: c, trigger: nil))
            }
            fin()
        }
        return true
    }
}
