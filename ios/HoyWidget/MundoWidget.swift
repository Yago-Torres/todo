import SwiftUI
import WidgetKit

/// «Tu mundo»: el escenario del hub (el mundo de vóxeles con el zorro) como lo dejaste al salir de Tom. La foto la hace
/// la app (MundoVista.swift → Almacen.guardaFotoMundo) cuando el escenario está listo y al salir del hub.
struct EntradaMundo: TimelineEntry {
    let date: Date
    let foto: Data?      // se decodifica al pintarla (los widgets tienen muy poca memoria)
    let angulo: Int
}

/// Una entrada cada 5 minutos, pasando por las fotos de los 8 ángulos: el archipiélago da la vuelta en 40 minutos.
/// iOS no deja animar un widget sin parar; entre una entrada y la siguiente hace un fundido.
struct ProveedorMundo: TimelineProvider {
    func placeholder(in context: Context) -> EntradaMundo { EntradaMundo(date: .now, foto: nil, angulo: 0) }

    func getSnapshot(in context: Context, completion: @escaping (EntradaMundo) -> Void) {
        completion(EntradaMundo(date: .now, foto: fotos().first, angulo: 0))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<EntradaMundo>) -> Void) {
        let fs = fotos()
        guard fs.count > 1 else {
            completion(Timeline(entries: [EntradaMundo(date: .now, foto: fs.first, angulo: 0)], policy: .after(Date().addingTimeInterval(3600))))
            return
        }
        let ahora = Date()
        let entradas = (0..<24).map { i in EntradaMundo(date: ahora.addingTimeInterval(Double(i) * 300), foto: fs[i % fs.count], angulo: i % fs.count) }
        completion(Timeline(entries: entradas, policy: .atEnd))
    }

    private func fotos() -> [Data] {
        let varias = Almacen.leeFotosMundo()
        return varias.isEmpty ? (Almacen.leeFotoMundo().map { [$0] } ?? []) : varias
    }
}

struct MundoWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "TomMundo", provider: ProveedorMundo()) { entrada in
            Group {
                if let datos = entrada.foto, let foto = UIImage(data: datos) {
                    Image(uiImage: foto).resizable().scaledToFill()
                        .id(entrada.angulo)
                        .transition(.opacity)
                } else {
                    Text("Enciende «Hoy nuevo» en Tom y abre el hub para ver aquí tu mundo")
                        .font(.caption)
                        .foregroundStyle(Color(hex: "#6F6F6B"))
                        .multilineTextAlignment(.center)
                        .padding()
                }
            }
            .accessibilityLabel("Tu mundo: el escenario de Hoy con el zorro")
            .containerBackground(for: .widget) {
                LinearGradient(colors: [Color(hex: "#E3CFA9"), Color(hex: "#F5ECDB")], startPoint: .top, endPoint: .bottom)
            }
        }
        .configurationDisplayName("Tu mundo")
        .description("El escenario de Hoy con el zorro, como lo dejaste al salir de Tom.")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
        .contentMarginsDisabled()
    }
}
