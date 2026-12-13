import SwiftUI
import WebKit
import WidgetKit

/// El mundo de vóxeles (mundo.html, el mismo que sirve la web: ~/todo/mundo/monta.py) en el escenario del hub. Va en el
/// paquete de la app (Hoy/Mundo/: mundo.html y three-0.128.0.min.js), así que pinta sin red. Tom le pasa el ánimo del
/// zorro y si está fuera de pantalla (`estado`); la página avisa al pintar («listo») y al tocarla («toque»), por el canal
/// «mundo». Uno solo para toda la app: el WebView se crea una vez y se reutiliza.
@MainActor
final class Mundo: NSObject, WKScriptMessageHandler {
    static let shared = Mundo()
    let vista: WKWebView
    var alToque: (() -> Void)?
    private var listo = false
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
        if let url = Bundle.main.url(forResource: "mundo", withExtension: "html") {
            vista.loadFileURL(url, allowingReadAccessTo: url.deletingLastPathComponent())
        }
    }

    func userContentController(_ c: WKUserContentController, didReceive m: WKScriptMessage) {
        guard let d = m.body as? [String: Any] else { return }
        if d["listo"] != nil {
            listo = true
            envia()
            Task { try? await Task.sleep(for: .seconds(3)); foto() }   // ya pintado: la foto para el widget
        }
        if d["toque"] != nil { alToque?() }
    }

    /// Lo que el mundo tiene que saber (se junta con lo anterior y se reenvía si la página se recarga).
    func estado(_ e: [String: Any]) {
        estadoActual.merge(e) { _, nuevo in nuevo }
        envia()
    }

    /// Una foto pequeña del escenario para el widget «Tu mundo» (al estar listo y al salir del hub).
    func foto() {
        guard listo, vista.window != nil, vista.bounds.width > 0 else { return }
        let c = WKSnapshotConfiguration()
        c.snapshotWidth = 400
        vista.takeSnapshot(with: c) { imagen, _ in
            guard let png = imagen?.pngData() else { return }
            Almacen.guardaFotoMundo(png)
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

/// El escenario de Hoy: el cielo según la hora real debajo (mientras carga) y el mundo con el zorro encima.
struct HubEscenario: View {
    var body: some View {
        TimelineView(.everyMinute) { contexto in
            let cielo = Self.cielo(Calendar.current.component(.hour, from: contexto.date))
            ZStack {
                LinearGradient(colors: [cielo.0, cielo.1], startPoint: .top, endPoint: .bottom)
                MundoWeb()
            }
            .frame(height: 270)
            .clipShape(RoundedRectangle(cornerRadius: Hub.radioEscena, style: .continuous))
        }
        .onAppear { Mundo.shared.estado(["pausa": false]) }
        .onDisappear {
            Mundo.shared.foto()
            Mundo.shared.estado(["pausa": true])
        }
        .accessibilityElement()
        .accessibilityLabel("El escenario de Hoy: la peña con el faro, un árbol y el zorro")
    }

    static func cielo(_ h: Int) -> (Color, Color) {
        if h >= 8 && h < 18 { return (Color(hex: "#E3CFA9"), Color(hex: "#F5ECDB")) }
        if (h >= 18 && h < 21) || (h >= 6 && h < 8) { return (Color(hex: "#3D3660"), Color(hex: "#EE9478")) }
        return (Color(hex: "#0B1020"), Color(hex: "#1B2236"))
    }
}
