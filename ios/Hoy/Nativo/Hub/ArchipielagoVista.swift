import SwiftUI
import WebKit

/// El archipiélago (archipielago.html, el mismo que abre la web: ~/todo/mundo/monta-archi.py), a pantalla completa al
/// tocar el escenario del hub. Va en el paquete (Hoy/Mundo/), sin red. Tocar una isla la acerca; tocarla otra vez, o su
/// tarjeta, manda {abrir: ruta} por el canal «mundo» y se abre esa sección. Se crea al abrirlo y se suelta al cerrarlo:
/// pesa bastante más que el escenario.
@MainActor
final class Archipielago: NSObject, WKScriptMessageHandler {
    let vista: WKWebView
    var alAbrir: ((String) -> Void)?

    override init() {
        let c = WKWebViewConfiguration()
        let canal = WKUserContentController()
        c.userContentController = canal
        vista = WKWebView(frame: .zero, configuration: c)
        super.init()
        canal.add(ManejadorDebil(self), name: "mundo")
        vista.isOpaque = false
        vista.backgroundColor = .clear
        vista.scrollView.backgroundColor = .clear
        vista.scrollView.isScrollEnabled = false
        vista.scrollView.contentInsetAdjustmentBehavior = .never
        if let url = Bundle.main.url(forResource: "archipielago", withExtension: "html") {
            vista.loadFileURL(url, allowingReadAccessTo: url.deletingLastPathComponent())
        }
    }

    func userContentController(_ c: WKUserContentController, didReceive m: WKScriptMessage) {
        guard let d = m.body as? [String: Any] else { return }
        if d["listo"] != nil { Task { await ponDatos() } }
        if let ruta = d["abrir"] as? String, ruta.hasPrefix("/") { alAbrir?(ruta) }
    }

    /// Los datos de verdad de cada isla (GET /api/mundo, o su copia sin red), en cuanto la página está lista.
    private func ponDatos() async {
        guard let r = try? await API.leeOCopia("/api/mundo"),
              let todo = try? JSONSerialization.jsonObject(with: r.datos) as? [String: Any],
              let islas = todo["islas"],
              let json = try? JSONSerialization.data(withJSONObject: ["islas": islas]),
              let s = String(data: json, encoding: .utf8) else { return }
        _ = try? await vista.evaluateJavaScript("window.mundo && window.mundo.estado(\(s))")
    }

    func suelta() {
        vista.configuration.userContentController.removeScriptMessageHandler(forName: "mundo")
        vista.stopLoading()
    }
}

/// WKUserContentController retiene a su manejador: este intermediario débil deja que el archipiélago se suelte al cerrar.
@MainActor
private final class ManejadorDebil: NSObject, WKScriptMessageHandler {
    weak var destino: Archipielago?
    init(_ destino: Archipielago) { self.destino = destino }
    func userContentController(_ c: WKUserContentController, didReceive m: WKScriptMessage) {
        destino?.userContentController(c, didReceive: m)
    }
}

private struct ArchipielagoWeb: UIViewRepresentable {
    let archipielago: Archipielago
    func makeUIView(context: Context) -> WKWebView { archipielago.vista }
    func updateUIView(_ v: WKWebView, context: Context) {}
}

/// La pantalla del archipiélago, con su botón de cerrar.
struct ArchipielagoVista: View {
    @Environment(\.dismiss) private var cerrar
    @State private var archipielago = Archipielago()

    var body: some View {
        ZStack(alignment: .topTrailing) {
            Hub.pantalla.ignoresSafeArea()
            ArchipielagoWeb(archipielago: archipielago).ignoresSafeArea()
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
            .accessibilityLabel("Cerrar el archipiélago")
        }
        .onAppear {
            Mundo.shared.estado(["pausa": true])
            archipielago.alAbrir = { ruta in
                cerrar()
                Haptica.shared.toca(.marcar)
                Navegador.shared.abre(ruta)
            }
        }
        .onDisappear {
            archipielago.suelta()
            Mundo.shared.estado(["pausa": false])
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("El archipiélago: toca una isla para acercarte y otra vez para abrir su sección")
    }
}
