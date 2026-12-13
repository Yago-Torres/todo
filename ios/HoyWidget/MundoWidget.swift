import SwiftUI
import WidgetKit

/// «Tu mundo»: el escenario del hub (el mundo de vóxeles con el zorro) como lo dejaste al salir de Tom. La foto la hace
/// la app (MundoVista.swift → Almacen.guardaFotoMundo) cuando el escenario está listo y al salir del hub.
struct EntradaMundo: TimelineEntry {
    let date: Date
    let foto: UIImage?
}

struct ProveedorMundo: TimelineProvider {
    func placeholder(in context: Context) -> EntradaMundo { EntradaMundo(date: .now, foto: nil) }

    func getSnapshot(in context: Context, completion: @escaping (EntradaMundo) -> Void) { completion(entrada()) }

    func getTimeline(in context: Context, completion: @escaping (Timeline<EntradaMundo>) -> Void) {
        completion(Timeline(entries: [entrada()], policy: .after(Date().addingTimeInterval(3600))))
    }

    private func entrada() -> EntradaMundo {
        EntradaMundo(date: .now, foto: Almacen.leeFotoMundo().flatMap { UIImage(data: $0) })
    }
}

struct MundoWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "TomMundo", provider: ProveedorMundo()) { entrada in
            Group {
                if let foto = entrada.foto {
                    Image(uiImage: foto).resizable().scaledToFill()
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
