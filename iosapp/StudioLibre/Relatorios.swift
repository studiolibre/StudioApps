import SwiftUI
import UIKit

/// Um relatório do painel, em parágrafos que o leitor de tela percorre um a um.
struct RelatorioView: View {
    let chave: String
    let titulo: String
    @State private var relatorio: RelatorioApp?
    @State private var erro: String?
    @State private var carregando = false

    var body: some View {
        List {
            if let erro = erro {
                Section("Alerta") { Text(erro).foregroundColor(.red) }
            }
            if let r = relatorio {
                Section(titulo) {
                    ForEach(Array(paragrafos(r.texto).enumerated()), id: \.offset) { _, p in
                        Text(p).textSelection(.enabled)
                    }
                }
                Text("O StudioLibre não substitui um profissional de saúde.").font(.footnote)
            } else if erro == nil {
                Text(carregando ? "Carregando." : "Puxe para atualizar.")
            }
        }
        .task { await carregar() }
        .refreshable { await carregar() }
    }

    private func paragrafos(_ texto: String) -> [String] {
        texto.components(separatedBy: "\n\n").map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
    }

    private func carregar() async {
        carregando = true
        defer { carregando = false }
        do {
            relatorio = try await Painel.buscar(chave)
            erro = nil
        } catch {
            let texto = (error as? LocalizedError)?.errorDescription ?? "Sem conexão com o servidor. Confira a internet e tente de novo."
            erro = texto
            anunciar(texto)
        }
    }
}
