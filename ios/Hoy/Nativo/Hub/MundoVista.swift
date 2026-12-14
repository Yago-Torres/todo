import SwiftUI
import WebKit
import WidgetKit

/// El escenario del hub: el archipiélago con el zorro paseando por Hoy (archipielago.html?modo=escenario, el mismo que
/// la portada de la web: ~/todo/mundo/monta-archi.py), girando solo y despacio. Va en el paquete (Hoy/Mundo/), sin red.
/// Tom le pasa el ánimo del zorro, la pausa y los datos de cada isla (`estado`); la página avisa al montarse («listo»)
/// por el canal «mundo». No recibe toques: tocar el escenario abre el archipiélago a pantalla completa (ahí sí se gira y
/// se tocan las islas) y deslizar de lado sigue pasando de sección. Uno solo para toda la app: se crea una vez.
@MainActor
final class Mundo: NSObject, WKScriptMessageHandler {
    static let shared = Mundo()
    let vista: WKWebView
    private var listo = false
    /// En grande (el escenario crecido en el hub), tocar una isla y luego su tarjeta abre la sección.
    var alAbrir: ((String) -> Void)?
    private var estadoActual: [String: Any] = [:]

    override init() {
        let c = WKWebViewConfiguration()
        let canal = WKUserContentController()
        c.userContentController = canal
        vista = WKWebView(frame: .zero, configuration: c)
        super.init()
        canal.add(self, name: "mundo")   // la app y el mundo viven lo mismo: el ciclo de retención no importa
        vista.isOpaque = false
        vista.backgroundColor = .clear
        vista.scrollView.backgroundColor = .clear
        vista.scrollView.isScrollEnabled = false
        vista.scrollView.contentInsetAdjustmentBehavior = .never
        vista.isAccessibilityElement = false
        vista.isUserInteractionEnabled = false
        if let url = Bundle.main.url(forResource: "archipielago", withExtension: "html"),
           let escenario = URL(string: url.absoluteString + "?modo=escenario") {
            vista.loadFileURL(escenario, allowingReadAccessTo: url.deletingLastPathComponent())
        }
    }

    func userContentController(_ c: WKUserContentController, didReceive m: WKScriptMessage) {
        guard let d = m.body as? [String: Any] else { return }
        if let ruta = d["abrir"] as? String, ruta.hasPrefix("/") { alAbrir?(ruta) }
        if d["listo"] != nil {
            listo = true
            envia()
            Task {
                await DatosMundo.shared.carga()   // las islas con tus datos (/api/mundo)
                let m = DatosMundo.shared
                if !m.islas.isEmpty { estado(["islas": m.islas, "apunta": m.apunta, "tiempo": m.tiempo]) }
                try? await Task.sleep(for: .seconds(3))
                foto()   // ya pintado: la foto para el widget
            }
        }
    }

    /// En grande se toca (girar, islas, el zorro) y deja de girar solo; en pequeño, solo se mira.
    func grande(_ si: Bool) {
        vista.isUserInteractionEnabled = si
        estado(["escenario": !si])
    }

    /// Lo que el mundo tiene que saber (se junta con lo anterior y se reenvía si la página se recarga).
    func estado(_ e: [String: Any]) {
        estadoActual.merge(e) { _, nuevo in nuevo }
        envia()
    }

    private var haciendoFotos = false

    /// Las fotos del escenario para el widget «Tu mundo»: el archipiélago desde 8 ángulos (el widget pasa de una a otra
    /// cada 5 minutos y parece que gira). Solo con el escenario en pequeño y a la vista.
    func foto() {
        guard listo, !haciendoFotos, vista.window != nil, vista.bounds.width > 0, !vista.isUserInteractionEnabled else { return }
        haciendoFotos = true
        Task { @MainActor in
            defer { haciendoFotos = false }
            let c = WKSnapshotConfiguration()
            c.snapshotWidth = 360
            let paso: Double = 2 * Double.pi / Double(Almacen.fotosMundo)
            for k in 0..<Almacen.fotosMundo {
                let angulo: Double = Double.pi / 4 + Double(k) * paso
                let js = "window.mundo && window.mundo.estado({angulo: " + String(angulo) + "})"
                _ = try? await vista.evaluateJavaScript(js)
                try? await Task.sleep(for: .milliseconds(350))
                guard vista.window != nil, let imagen = try? await vista.takeSnapshot(configuration: c),
                      let jpg = imagen.jpegData(compressionQuality: 0.8) else { return }
                Almacen.guardaFotoMundo(jpg, angulo: k)
            }
            WidgetCenter.shared.reloadTimelines(ofKind: "TomMundo")
        }
    }

    private func envia() {
        guard listo, let json = try? JSONSerialization.data(withJSONObject: estadoActual), let s = String(data: json, encoding: .utf8) else { return }
        vista.evaluateJavaScript("window.mundo && window.mundo.estado(\(s))")
    }
}

private struct MundoWeb: UIViewRepresentable {
    func makeUIView(context: Context) -> WKWebView { Mundo.shared.vista }
    func updateUIView(_ v: WKWebView, context: Context) {}
}

/// El escenario de Hoy: el cielo según la hora real debajo (mientras carga) y el archipiélago con el zorro encima.
/// Tocarlo lo pone en grande ahí mismo (`grande`): crece, se gira con el dedo, se tocan las islas y el zorro.
struct HubEscenario: View {
    var grande = false
    var alTocar: () -> Void = {}
    var alCerrar: () -> Void = {}
    var body: some View {
        TimelineView(.everyMinute) { contexto in
            let cielo = Self.cielo(Calendar.current.component(.hour, from: contexto.date))
            ZStack {
                LinearGradient(colors: [cielo.0, cielo.1], startPoint: .top, endPoint: .bottom)
                MundoWeb()
            }
            .frame(height: grande ? min(UIScreen.main.bounds.height * 0.7, 640) : 270)
            .clipShape(RoundedRectangle(cornerRadius: Hub.radioEscena, style: .continuous))
            .contentShape(RoundedRectangle(cornerRadius: Hub.radioEscena, style: .continuous))
            .onTapGesture { if !grande { alTocar() } }
            .overlay(alignment: .topTrailing) {
                if grande {
                    Button(action: alCerrar) {
                        Image(systemName: "arrow.down.right.and.arrow.up.left")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(Hub.texto)
                            .frame(width: 44, height: 44)
                            .background(.ultraThinMaterial, in: Circle())
                    }
                    .padding(10)
                    .accessibilityLabel("Hacer pequeño el archipiélago")
                }
            }
        }
        .onChange(of: grande) { _, si in Mundo.shared.grande(si) }
        .onAppear { Mundo.shared.estado(["pausa": false]) }
        .onDisappear {
            Mundo.shared.foto()
            Mundo.shared.estado(["pausa": true])
        }
        .accessibilityElement()
        .accessibilityLabel("El archipiélago, con el zorro en la isla de Hoy")
        .accessibilityHint(grande ? "Gíralo y toca una isla dos veces para abrir su sección" : "Tócalo para verlo en grande")
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { alTocar() }
    }

    static func cielo(_ h: Int) -> (Color, Color) {
        if h >= 8 && h < 18 { return (Color(hex: "#E3CFA9"), Color(hex: "#F5ECDB")) }
        if (h >= 18 && h < 21) || (h >= 6 && h < 8) { return (Color(hex: "#3D3660"), Color(hex: "#EE9478")) }
        return (Color(hex: "#0B1020"), Color(hex: "#1B2236"))
    }
}
