import SwiftUI
import UserNotifications

/// Aviso local el día antes de cada cargo recurrente previsto («Mañana se cobra Netflix: 12,99 €»), a las 10:00.
/// Apagado desde el 01/01/2027 (Yago: solo los avisos principales): `activos` es siempre false y al llegar el resumen se
/// borran los que quedaran; Configurar ya no tiene el interruptor. Van con su propio
/// prefijo, así que Avisos.programa (que rehace los «hoy.…») no los toca. Se reprograman cada vez que llega el resumen.
enum AvisosRecurrentes {
    static let claveYago = "gastos.avisoRecurrentes"
    static let claveAitana = "gastos.avisoRecurrentesAitana"
    /// Como mucho tantos por instancia: iOS guarda 64 pendientes entre todos los avisos de Tom.
    private static let maximo = 4

    static func activos(_ inst: InstanciaGastos) -> Bool { false }

    private static func prefijo(_ inst: InstanciaGastos) -> String { "gastos.\(inst.rawValue).recurrente." }

    static func programa(_ inst: InstanciaGastos, _ lista: [Recurrente]) {
        let activos = activos(inst), pre = prefijo(inst)
        let cal = Calendar.current
        // lo que hay que programar se calcula ya (las fechas), y se manda en segundo plano
        var nuevos: [UNNotificationRequest] = []
        if activos {
            for r in lista.filter({ $0.estado != "no" }).sorted(by: { $0.proximo < $1.proximo }) {
                guard nuevos.count < maximo, let prox = FechaGasto.fecha(r.proximo),
                      let antes = cal.date(byAdding: .day, value: -1, to: prox),
                      let cuando = cal.date(bySettingHour: 10, minute: 0, second: 0, of: antes), cuando > Date() else { continue }
                let c = UNMutableNotificationContent()
                c.title = "Mañana se cobra \(r.n)"
                c.body = "\(Eur.texto(r.importe)), \(r.periodo)" + (inst == .aitana ? ". Gastos de Aitana." : ".")
                c.sound = .default
                c.threadIdentifier = "gastos.recurrentes"
                c.userInfo = ["ruta": "/gastos.html"]
                let disparo = UNCalendarNotificationTrigger(
                    dateMatching: cal.dateComponents([.year, .month, .day, .hour, .minute], from: cuando), repeats: false)
                nuevos.append(UNNotificationRequest(identifier: pre + r.clave + "." + r.proximo, content: c, trigger: disparo))
            }
        }
        let programar = nuevos
        Task.detached {
            let centro = UNUserNotificationCenter.current()
            let viejos = await centro.pendingNotificationRequests().map(\.identifier).filter { $0.hasPrefix(pre) }
            centro.removePendingNotificationRequests(withIdentifiers: viejos)
            for n in programar { try? await centro.add(n) }
        }
    }

    /// Al cambiar el interruptor: pide los recurrentes de ahora (o la copia) y vuelve a programar.
    @MainActor
    static func reprograma(_ inst: InstanciaGastos) async {
        guard activos(inst) else { programa(inst, []); return }
        _ = await Avisos.pidePermiso()
        guard let r = try? await API.leeOCopia("\(inst.base)/resumen"),
              let resumen = try? JSONDecoder().decode(ResumenGastos.self, from: r.datos) else { return }
        programa(inst, resumen.recurrentes)
    }
}
