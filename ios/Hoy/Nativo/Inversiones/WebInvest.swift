import SwiftUI
import UIKit
import WebKit

/// invest.yagotg.dev dentro de Tom (04/12, Yago: «que me pueda abrir la propia página de invest como si fuera en la
/// aplicación; no hace falta que sea un port a Swift»). Es la web en un WKWebView, no una copia nativa.
///
/// Cloudflare Access: cada carga de la página (no las peticiones de dentro) lleva el service token de Tom; Access contesta
/// con su cookie `CF_Authorization` y con ella pasan las peticiones de la propia página. Si una navegación llega sin las
/// cabeceras (un enlace, una redirección), se cancela y se repite con ellas. El login de invest es el de la web (cookie
/// `inv_sesion`): se hace una vez y se queda en el almacén persistente de WebKit. Lo que no es de invest (noticias, la
/// SEC, Yahoo…) se abre en Safari.
struct PantallaWebInvest: View {
    /// Lo que va detrás del dominio: "/" o "/#/c/NVDA" (la ficha de una empresa).
    var ruta = "/"
    @Environment(\.dismiss) private var cierra
    @State private var web = WebInvest()

    var body: some View {
        NavigationStack {
            VistaWebInvest(web: web)
                .ignoresSafeArea(edges: .bottom)
                .overlay {
                    if let e = web.error {
                        VStack(spacing: Tema.Espacio.m) {
                            Text(e).font(Tema.fuente(.texto)).foregroundStyle(Tema.peligro).multilineTextAlignment(.center)
                            Button("Reintentar") { web.recarga() }.buttonStyle(.borderedProminent)
                        }
                        .padding(Tema.Espacio.l)
                        .carta()
                        .padding(Tema.Espacio.l)
                    }
                }
                .overlay(alignment: .top) {
                    if web.cargando { ProgressView(value: web.progreso).progressViewStyle(.linear).tint(Tema.acento) }
                }
                .navigationTitle("invest")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .topBarLeading) { Button("Cerrar") { cierra() } }
                    ToolbarItemGroup(placement: .topBarTrailing) {
                        Button { web.vista.goBack() } label: { Image(systemName: "chevron.backward") }
                            .disabled(!web.atras)
                            .accessibilityLabel("Atrás")
                        Button { web.recarga() } label: { Image(systemName: "arrow.clockwise") }
                            .accessibilityLabel("Recargar")
                    }
                }
        }
        .task { web.abre(ruta) }
        .onAppear { Uso.apunta("inversiones:web") }
    }
}

private struct VistaWebInvest: UIViewRepresentable {
    let web: WebInvest
    func makeUIView(context: Context) -> WKWebView { web.vista }
    func updateUIView(_ v: WKWebView, context: Context) {}
}

@MainActor @Observable
final class WebInvest: NSObject, WKNavigationDelegate, WKUIDelegate {
    static let base = URL(string: "https://invest.yagotg.dev")!

    let vista: WKWebView
    var atras = false
    var cargando = false
    var progreso = 0.0
    var error: String?
    @ObservationIgnored private var vigilancias: [NSKeyValueObservation] = []

    override init() {
        let c = WKWebViewConfiguration()
        c.websiteDataStore = .default()   // persistente: el login de invest sigue al volver a abrir
        vista = WKWebView(frame: .zero, configuration: c)
        super.init()
        vista.navigationDelegate = self
        vista.uiDelegate = self
        vista.allowsBackForwardNavigationGestures = true
        vista.isOpaque = false
        vista.backgroundColor = .systemBackground
        let tirar = UIRefreshControl()
        tirar.addAction(UIAction { [weak self] acc in
            self?.recarga()
            (acc.sender as? UIRefreshControl)?.endRefreshing()
        }, for: .valueChanged)
        vista.scrollView.refreshControl = tirar
        vigilancias = [
            // WebKit avisa de estos cambios en el hilo principal
            vista.observe(\.canGoBack) { [weak self] v, _ in MainActor.assumeIsolated { self?.atras = v.canGoBack } },
            vista.observe(\.estimatedProgress) { [weak self] v, _ in MainActor.assumeIsolated { self?.progreso = v.estimatedProgress } },
            vista.observe(\.isLoading) { [weak self] v, _ in MainActor.assumeIsolated { self?.cargando = v.isLoading } },
        ]
    }

    func abre(_ ruta: String) {
        guard vista.url == nil else { return }
        carga(URL(string: ruta, relativeTo: Self.base)?.absoluteURL ?? Self.base)
    }

    func recarga() {
        carga(vista.url ?? Self.base)
    }

    private func carga(_ url: URL) {
        guard let p = Self.peticion(url) else {
            error = "Faltan las claves de Cloudflare Access: configúralas en Ajustes de Tom."
            return
        }
        error = nil
        vista.load(p)
    }

    private static func peticion(_ url: URL) -> URLRequest? {
        guard let claves = Almacen.claves else { return nil }
        var p = URLRequest(url: url)
        p.setValue(claves.cfId, forHTTPHeaderField: "CF-Access-Client-Id")
        p.setValue(claves.cfSecret, forHTTPHeaderField: "CF-Access-Client-Secret")
        return p
    }

    private static func esInvest(_ url: URL) -> Bool { url.host == base.host }

    // MARK: WKNavigationDelegate

    func webView(_ w: WKWebView, decidePolicyFor a: WKNavigationAction) async -> WKNavigationActionPolicy {
        guard let url = a.request.url else { return .allow }
        if !Self.esInvest(url) {
            // fuera de invest: un enlace tocado o una ventana nueva va a Safari; lo demás (el login de Access, iframes) aquí
            if ["http", "https"].contains(url.scheme ?? ""), a.navigationType == .linkActivated || a.targetFrame == nil {
                UIApplication.shared.open(url, options: [:], completionHandler: nil)   // no la async: en una función async el compilador la elegiría
                return .cancel
            }
            return .allow
        }
        let principal = a.targetFrame?.isMainFrame ?? true
        let sinCabeceras = a.request.value(forHTTPHeaderField: "CF-Access-Client-Id") == nil
        // la web es de una página con rutas tras «#»: cambiar solo el fragmento no es una carga nueva
        let soloFragmento = w.url.map { $0.host == url.host && $0.path == url.path && $0.query == url.query && url.fragment != nil } ?? false
        if principal, sinCabeceras, !soloFragmento, (a.request.httpMethod ?? "GET") == "GET", let p = Self.peticion(url) {
            Task { @MainActor in w.load(p) }   // después de cancelar esta
            return .cancel
        }
        return .allow
    }

    func webView(_ w: WKWebView, didFailProvisionalNavigation n: WKNavigation!, withError e: Error) { falla(e) }
    func webView(_ w: WKWebView, didFail n: WKNavigation!, withError e: Error) { falla(e) }
    func webView(_ w: WKWebView, didFinish n: WKNavigation!) { error = nil }

    private func falla(_ e: Error) {
        let ns = e as NSError
        // cancelada: la repetimos nosotros con las cabeceras (o el usuario tocó otra cosa)
        if ns.domain == NSURLErrorDomain && ns.code == NSURLErrorCancelled { return }
        if ns.domain == "WebKitErrorDomain" && ns.code == 102 { return }   // «frame load interrupted» al cancelar
        error = "No se pudo abrir invest: \(e.localizedDescription)"
    }

    // MARK: WKUIDelegate

    /// window.open / target="_blank": lo de invest en esta misma vista, lo demás en Safari.
    func webView(_ w: WKWebView, createWebViewWith c: WKWebViewConfiguration, for a: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        if let url = a.request.url {
            if Self.esInvest(url) { carga(url) } else { UIApplication.shared.open(url, options: [:], completionHandler: nil) }
        }
        return nil
    }
}
