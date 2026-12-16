import UIKit
import UserNotifications

/// Los «¿sigues?» del uso de apps. iOS no deja que una app te saque de otra (eso es Screen Time API, de pago): al abrir
/// una app vigilada («Abrir app»), avisos locales a los 10, 20, 30… min (configurable) con «Lo dejo» (te trae a Tom y
/// cuenta que lo dejaste) y «Sigo». Se cancelan al cerrarla («App cerrada»).
enum FrenoAvisos {
    static let categoria = "freno"
    private static let accionSalir = "freno.salir"
    private static let accionSigo = "freno.mas"
    private static let maxAvisos = 6
    /// Los ids NO empiezan por «hoy.»: Avisos.programa() borra los pendientes con ese prefijo.
    private static func id(_ app: AppFrenada, _ i: Int) -> String { "freno.aviso.\(app.rawValue).\(i)" }

    static var activos: Bool { Almacen.defaults.object(forKey: "freno.avisos") as? Bool ?? true }
    static var cada: Int { min(30, max(1, Almacen.defaults.object(forKey: "freno.avisoCada") as? Int ?? 10)) }
    static var veces: Int { min(maxAvisos, max(1, Almacen.defaults.object(forKey: "freno.avisoVeces") as? Int ?? 3)) }

    /// Los minutos de los avisos: 10, 20, 30 por defecto.
    static var minutos: [Int] { (1...veces).map { $0 * cada } }

    static func resumenMinutos(cada: Int, veces: Int) -> String {
        (1...max(1, veces)).map { String($0 * cada) }.joined(separator: ", ")
    }

    /// Los botones del aviso (los registra Avisos.registraCategorias junto a los demás).
    static func categoriaNotificacion() -> UNNotificationCategory {
        UNNotificationCategory(
            identifier: categoria,
            actions: [UNNotificationAction(identifier: accionSalir, title: "Lo dejo", options: [.foreground]),
                      UNNotificationAction(identifier: accionSigo, title: "Sigo", options: [])],
            intentIdentifiers: [], options: [])
    }

    static func cancela(_ app: AppFrenada) {
        let ids = (0..<maxAvisos + 1).map { id(app, $0) }
        let centro = UNUserNotificationCenter.current()
        centro.removePendingNotificationRequests(withIdentifiers: ids)
        centro.removeDeliveredNotifications(withIdentifiers: ids)
    }

    /// Programa los avisos que quedan desde el inicio del rato (los de antes se quitan).
    static func programa(_ app: AppFrenada) async {
        cancela(app)
        guard activos else { return }
        let centro = UNUserNotificationCenter.current()
        let ajustes = await centro.notificationSettings()
        guard ajustes.authorizationStatus == .authorized || ajustes.authorizationStatus == .provisional else { return }
        // «urgente» necesita un permiso que la cuenta gratis no tiene: sin él, aviso normal
        let urgente = ajustes.timeSensitiveSetting != .notSupported

        let ahora = Date()
        let inicio = Freno.inicio(app) ?? ahora
        let marcas = minutos.map { ($0, inicio.addingTimeInterval(Double($0) * 60)) }.filter { $0.1 > ahora.addingTimeInterval(5) }
        for (i, (m, cuando)) in marcas.enumerated() {
            let c = UNMutableNotificationContent()
            c.title = "Tom"
            c.body = "Llevas \(m) min en \(app.nombre). ¿Sigues?"
            c.sound = .default
            c.categoryIdentifier = categoria
            c.threadIdentifier = "freno.\(app.rawValue)"
            if urgente { c.interruptionLevel = .timeSensitive }
            c.userInfo = ["app": app.rawValue]
            let disparo = UNTimeIntervalNotificationTrigger(timeInterval: max(1, cuando.timeIntervalSince(ahora)), repeats: false)
            try? await centro.add(UNNotificationRequest(identifier: id(app, i + 1), content: c, trigger: disparo))
        }
    }

    /// El toque o los botones de un aviso del freno. Devuelve true si era de aquí.
    static func maneja(_ respuesta: UNNotificationResponse, _ fin: @escaping () -> Void) -> Bool {
        let peticion = respuesta.notification.request
        guard peticion.content.categoryIdentifier == categoria,
              let nombre = peticion.content.userInfo["app"] as? String,
              let app = AppFrenada(rawValue: nombre) else { return false }
        // «Lo dejo»: Tom ya viene al frente (y la otra app a segundo plano); se cuenta lo que llevabas.
        // «Sigo» o tocar el aviso: nada (tocarlo también abre Tom, que ya es salir).
        if respuesta.actionIdentifier == accionSalir { Freno.dejala(app) }
        fin()
        return true
    }
}
