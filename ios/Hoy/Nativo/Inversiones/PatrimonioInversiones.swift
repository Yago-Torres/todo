import SwiftUI

// Patrimonio (01/12, bancos.py en la Pi): lo que tienes y dónde. Los saldos de Santander, N26 y Trade Republic llegan por
// Enable Banking (PSD2) y se suma la cartera de invest. Un traspaso entre tus cuentas no cambia el total. Como el resto de
// Inversiones, las cuentas las hace el servidor (`informe.patrimonio`); aquí solo se pinta y se piden permisos.

struct SitioPatrimonioInv: Decodable, Hashable {
    var banco: String
    var nombre: String
    var cuenta: String
    var iban4: String
    var importe: Double?
    var dia: String?
    var tipo: String        // efectivo | inversion
}

struct PatrimonioInv: Decodable, Hashable {
    var total: Double?
    var invertido: Double?
    var efectivo: Double?                   // total − invertido (01/12, Yago: «para poder ver separado cuánto tengo en cash»)
    var sitios: [SitioPatrimonioInv]?
    var porBanco: [String: Double]?
    var caducan: [String: String]?
    var faltan: [String]?
    var error: String?

    enum CodingKeys: String, CodingKey {
        case total, invertido, efectivo, sitios, caducan, faltan, error
        case porBanco = "por_banco"
    }

    static let nombres = ["santander": "Santander", "n26": "N26", "tr": "Trade Republic"]
}

private struct URLBanco: Decodable { var url: String }
private struct FallosBancos: Decodable { var fallos: [String] }

extension DatosInversiones {
    /// La URL del banco para dar (o renovar) el permiso; nil si no se ha podido.
    func conectaBanco(_ banco: String) async -> URL? {
        do {
            let r = try await API.datos("/api/bancos/conecta", metodo: "POST", json: ["banco": banco])
            return URL(string: try JSONDecoder().decode(URLBanco.self, from: r).url)
        } catch {
            avisa("No se ha podido: \(error.localizedDescription)", error: true)
            return nil
        }
    }

    func actualizaSaldos() async {
        do {
            let r = try await API.datos("/api/bancos/saldos", metodo: "POST", json: [String: Any]())
            let f = try JSONDecoder().decode(FallosBancos.self, from: r).fallos
            await carga()
            avisa(f.isEmpty ? "Saldos al día" : f[0], error: !f.isEmpty)
        } catch {
            avisa("No se ha podido: \(error.localizedDescription)", error: true)
        }
    }
}

/// La carta de Cartera: total, reparto por banco, una fila por cuenta y los botones de conectar o renovar.
struct PatrimonioInvCarta: View {
    let p: PatrimonioInv
    /// «no mires»: las cifras, borrosas
    let tapa: Bool
    @State private var datos = DatosInversiones.shared
    @State private var ocupado: String?
    @Environment(\.openURL) private var abre

    private var bancos: [(String, Double)] { (p.porBanco ?? [:]).sorted { $0.value > $1.value } }

    var body: some View {
        VStack(alignment: .leading, spacing: Tema.Espacio.s) {
            Text("Patrimonio").font(Tema.fuente(.seccion)).foregroundStyle(Tema.texto)
            if let e = p.error {
                Text("Sin datos de los bancos: \(e)").font(Tema.fuente(.pequeno)).foregroundStyle(Tema.aviso)
            }
            VStack(alignment: .leading, spacing: Tema.Espacio.s) {
                Text(DineroES.eur(p.total)).font(Tema.fuente(.cifra)).foregroundStyle(Tema.texto)
                    .contentTransition(.numericText())
                if let inv = p.invertido, let ef = p.efectivo {
                    HStack(spacing: Tema.Espacio.m) {
                        parte("Invertido", inv)
                        parte("Efectivo", ef)
                    }
                }
                barra
                ForEach(Array((p.sitios ?? []).enumerated()), id: \.offset) { _, s in fila(s) }
            }
            .blur(radius: tapa ? 10 : 0)
            .allowsHitTesting(!tapa)
            .accessibilityHidden(tapa)
            if let c = p.caducan, !c.isEmpty {
                Text("Los traspasos entre tus cuentas no cambian el total. " + c.sorted { $0.key < $1.key }
                    .map { "\(PatrimonioInv.nombres[$0.key] ?? $0.key): permiso hasta \(FechasES.larga(String($0.value.prefix(10))))" }
                    .joined(separator: " · "))
                    .font(Tema.fuente(.pequeno)).foregroundStyle(Tema.suave)
                    .fixedSize(horizontal: false, vertical: true)
            }
            botones
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .carta()
    }

    private var barra: some View {
        GeometryReader { geo in
            let total = max(bancos.reduce(0) { $0 + max(0, $1.1) }, 0.01)
            HStack(spacing: 0) {
                ForEach(Array(bancos.enumerated()), id: \.offset) { i, b in
                    Rectangle().fill(ColoresInv.de(i)).frame(width: geo.size.width * max(0, b.1) / total)
                }
            }
            .clipShape(Capsule())
        }
        .frame(height: 8)
        .accessibilityLabel(bancos.map { "\($0.0) \(DineroES.eur($0.1))" }.joined(separator: ", "))
    }

    private func parte(_ titulo: String, _ v: Double) -> some View {
        (Text("\(titulo) ").foregroundStyle(Tema.suave) + Text(DineroES.eur(v)).foregroundStyle(Tema.texto).fontWeight(.semibold))
            .font(Tema.fuente(.texto)).monospacedDigit()
    }

    private func fila(_ s: SitioPatrimonioInv) -> some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 2) {
                Text(s.nombre).font(Tema.fuente(.texto, peso: .medium)).foregroundStyle(Tema.texto)
                Text(s.cuenta + (s.iban4.isEmpty ? "" : " ···\(s.iban4)"))
                    .font(Tema.fuente(.pequeno)).foregroundStyle(Tema.suave).lineLimit(1)
            }
            Spacer(minLength: Tema.Espacio.s)
            Text(s.importe.map { DineroES.eur($0) } ?? "sin saldo")
                .font(Tema.fuente(.texto)).foregroundStyle(Tema.texto).monospacedDigit()
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .combine)
    }

    /// «Conectar X» para lo que falta, «Renovar X» a 15 días de caducar y «Actualizar saldos».
    private var botones: some View {
        let ahora = Date()
        let iso = ISO8601DateFormatter()
        iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let renovar = (p.caducan ?? [:]).filter { _, v in
            let d = iso.date(from: v) ?? ISO8601DateFormatter().date(from: v)
            return d.map { $0.timeIntervalSince(ahora) < 15 * 86400 } ?? false
        }.keys.sorted()
        return HStack(spacing: Tema.Espacio.s) {
            ForEach(p.faltan ?? [], id: \.self) { b in boton(b, "Conectar \(PatrimonioInv.nombres[b] ?? b)", destacado: true) }
            ForEach(renovar, id: \.self) { b in boton(b, "Renovar \(PatrimonioInv.nombres[b] ?? b)", destacado: true) }
            if !(p.caducan ?? [:]).isEmpty {
                Button {
                    ocupado = "saldos"
                    Task { await datos.actualizaSaldos(); ocupado = nil }
                } label: {
                    HStack(spacing: 6) {
                        if ocupado == "saldos" { ProgressView().controlSize(.small) } else { Image(systemName: "arrow.clockwise") }
                        Text("Actualizar saldos")
                    }
                    .font(Tema.fuente(.pequeno, peso: .medium)).foregroundStyle(Tema.acento)
                }
                .disabled(ocupado != nil)
            }
        }
        .buttonStyle(.plain)
        .padding(.top, Tema.Espacio.xs)
    }

    private func boton(_ banco: String, _ texto: String, destacado: Bool) -> some View {
        Button {
            ocupado = banco
            Task {
                if let u = await datos.conectaBanco(banco) { abre(u) }
                ocupado = nil
            }
        } label: {
            Text(ocupado == banco ? "Abriendo…" : texto)
                .font(Tema.fuente(.pequeno, peso: .semibold))
                .foregroundStyle(Tema.acentoTexto)
                .padding(.horizontal, 12).padding(.vertical, 7)
                .background(Tema.acento, in: Capsule())
        }
        .disabled(ocupado != nil)
    }
}
