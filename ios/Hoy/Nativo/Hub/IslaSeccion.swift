import SwiftUI
import WebKit

/// Los datos de verdad de cada isla (GET /api/mundo, series.islas), pedidos una vez y compartidos por las secciones.
@MainActor @Observable
final class DatosMundo {
    static let shared = DatosMundo()
    private(set) var islas: [String: Any] = [:]
    /// La isla a la que apunta el faro hoy ({id, motivo}) y el tiempo (sol, nubes, lluvia, nieve), de /api/mundo.
    private(set) var apunta: Any = NSNull()
    private(set) var tiempo: Any = NSNull()
    @ObservationIgnored private var ultima: Date?

    func carga() async {
        if let ultima, Date().timeIntervalSince(ultima) < 300, !islas.isEmpty { return }
        guard let r = try? await API.leeOCopia("/api/mundo"),
              let todo = try? JSONSerialization.jsonObject(with: r.datos) as? [String: Any],
              let islas = todo["islas"] as? [String: Any] else { return }
        self.islas = islas
        apunta = todo["apunta"] ?? NSNull()
        tiempo = todo["tiempo"] ?? NSNull()
        ultima = Date()
    }
}

/// Una isla (isla-<id>.html, generada en ~/todo/mundo/monta-islas.py; copia en Hoy/Mundo/) en un WebView: carga del
/// paquete, sin red; al estar lista recibe sus datos; en franja, tocarla avisa (`alTocar`).
@MainActor
final class IslaWeb: NSObject, WKScriptMessageHandler {
    let vista: WKWebView
    let id: String
    var alTocar: (() -> Void)?

    init(id: String, franja: Bool) {
        self.id = id
        let c = WKWebViewConfiguration()
        let canal = WKUserContentController()
        c.userContentController = canal
        vista = WKWebView(frame: .zero, configuration: c)
        super.init()
        canal.add(ManejadorIsla(self), name: "mundo")
        vista.isOpaque = false
        vista.backgroundColor = .clear
        vista.scrollView.backgroundColor = .clear
        vista.scrollView.isScrollEnabled = false
        vista.scrollView.contentInsetAdjustmentBehavior = .never
        // en franja la isla no recibe toques: deslizar de lado pasa de sección y tocarla la abre (FranjaIsla)
        vista.isUserInteractionEnabled = !franja
        if let url = Bundle.main.url(forResource: "isla-\(id)", withExtension: "html"),
           let conModo = URL(string: url.absoluteString + (franja ? "?modo=franja" : "")) {
            vista.loadFileURL(conModo, allowingReadAccessTo: url.deletingLastPathComponent())
        }
    }

    func userContentController(_ c: WKUserContentController, didReceive m: WKScriptMessage) {
        guard let d = m.body as? [String: Any] else { return }
        if d["listo"] != nil { Task { await ponDatos() } }
        if d["toque"] != nil { alTocar?() }
    }

    private func ponDatos() async {
        await DatosMundo.shared.carga()
        guard let isla = DatosMundo.shared.islas[id],
              let json = try? JSONSerialization.data(withJSONObject: ["isla": isla]),
              let s = String(data: json, encoding: .utf8) else { return }
        _ = try? await vista.evaluateJavaScript("window.mundo && window.mundo.estado(\(s))")
    }

    func pausa(_ si: Bool) {
        vista.evaluateJavaScript("window.mundo && window.mundo.estado({pausa: \(si)})")
    }

    func suelta() {
        vista.configuration.userContentController.removeScriptMessageHandler(forName: "mundo")
        vista.stopLoading()
    }
}

/// WKUserContentController retiene a su manejador: así la isla se suelta al salir de la sección.
@MainActor
private final class ManejadorIsla: NSObject, WKScriptMessageHandler {
    weak var destino: IslaWeb?
    init(_ destino: IslaWeb) { self.destino = destino }
    func userContentController(_ c: WKUserContentController, didReceive m: WKScriptMessage) {
        destino?.userContentController(c, didReceive: m)
    }
}

private struct IslaWebVista: UIViewRepresentable {
    let isla: IslaWeb
    func makeUIView(context: Context) -> WKWebView { isla.vista }
    func updateUIView(_ v: WKWebView, context: Context) {}
}

/// La isla de una sección, en una franja arriba de su pantalla (con el hub de portada: Configurar → «Hoy nuevo», encendido por defecto).
/// Tocarla la abre a pantalla completa, con sus zonas. ids: pueblo, ruina, arbol, embalse, inversion, pendientes.
struct IslaSeccion: View {
    let id: String
    var alto: CGFloat = 240
    @AppStorage("hubPortada", store: Almacen.defaults) private var hubNuevo = true

    var body: some View {
        if hubNuevo { FranjaIsla(id: id, alto: alto) }
    }
}

private struct FranjaIsla: View {
    let id: String
    let alto: CGFloat
    @State private var isla: IslaWeb
    @State private var completa = false

    init(id: String, alto: CGFloat) {
        self.id = id
        self.alto = alto
        _isla = State(initialValue: IslaWeb(id: id, franja: true))
    }

    var body: some View {
        TimelineView(.everyMinute) { contexto in
            let cielo = HubEscenario.cielo(Calendar.current.component(.hour, from: contexto.date))
            ZStack {
                LinearGradient(colors: [cielo.0, cielo.1], startPoint: .top, endPoint: .bottom)
                IslaWebVista(isla: isla)
            }
            .frame(height: alto)
            .clipShape(RoundedRectangle(cornerRadius: Hub.radioEscena, style: .continuous))
            .contentShape(RoundedRectangle(cornerRadius: Hub.radioEscena, style: .continuous))
            .onTapGesture { completa = true }
        }
        .onAppear {
            isla.pausa(false)
            isla.alTocar = { completa = true }
        }
        .onDisappear { isla.pausa(true) }
        .fullScreenCover(isPresented: $completa) { IslaCompleta(id: id) }
        .accessibilityElement()
        .accessibilityLabel("La isla de esta sección, con el zorro")
        .accessibilityHint("Ábrela a pantalla completa para ver sus zonas")
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { completa = true }
    }
}

/// La isla a pantalla completa: se gira, se tocan sus zonas; el zorro sigue a lo suyo.
struct IslaCompleta: View {
    let id: String
    @Environment(\.dismiss) private var cerrar
    @State private var isla: IslaWeb

    init(id: String) {
        self.id = id
        _isla = State(initialValue: IslaWeb(id: id, franja: false))
    }

    var body: some View {
        ZStack(alignment: .topTrailing) {
            Hub.pantalla.ignoresSafeArea()
            IslaWebVista(isla: isla).ignoresSafeArea()
            Button {
                cerrar()
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(Hub.texto)
                    .frame(width: 44, height: 44)
                    .background(.ultraThinMaterial, in: Circle())
            }
            .padding(.trailing, 16)
            .padding(.top, 8)
            .accessibilityLabel("Cerrar la isla")
        }
        .onDisappear { isla.suelta() }
    }
}
