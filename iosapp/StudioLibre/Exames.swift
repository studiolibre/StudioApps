import SwiftUI

/// Resultados de exames conferidos, agrupados em categorias que saem dos próprios dados (Hemograma, Lipídios...).

struct PontoExame: Decodable {
    let dia: String
    let valor: Double
    init(from decoder: Decoder) throws {
        var c = try decoder.unkeyedContainer()
        dia = try c.decode(String.self)
        valor = try c.decode(Double.self)
    }
}

struct ItemExame: Decodable, Identifiable {
    let chave: String
    let nome: String
    let valor: String
    let unidade: String
    let sinal: String
    let situacao: String
    let dia: String
    let referencia: String
    let anterior: String
    let pontos: [PontoExame]
    var id: String { chave }
}

struct CategoriaExames: Decodable, Identifiable {
    let grupo: String
    let total: Int
    let fora: Int
    let itens: [ItemExame]
    var id: String { grupo }

    var resumo: String {
        var t = "\(grupo), \(total) \(total == 1 ? "exame" : "exames")"
        if fora > 0 { t += ", \(fora) fora da referência" }
        return t
    }
}

struct RespostaCategorias: Decodable { let categorias: [CategoriaExames] }

extension Painel {
    static func categoriasDeExames() async throws -> [CategoriaExames] {
        let dados = try await chamar("categorias")
        guard let r = try? JSONDecoder().decode(RespostaCategorias.self, from: dados) else { throw ErroPainel.formato }
        return r.categorias
    }
}

struct ExamesView: View {
    @State private var categorias: [CategoriaExames] = []
    @State private var carregou = false
    @State private var erro: String?

    var body: some View {
        List {
            if let erro = erro { Section { Text(erro).foregroundColor(Cor.erro) }.grupoStudio() }
            if !carregou && erro == nil { Section { Text("Carregando.") }.grupoStudio() }
            if carregou && categorias.isEmpty && erro == nil {
                Section { Text("Ainda não há resultados de exames conferidos. Adicione um exame em Documentos e confira os valores; os resultados aparecem aqui, agrupados por categoria.") }.grupoStudio()
            }
            if !categorias.isEmpty {
                Section("Categorias") {
                    ForEach(categorias) { c in
                        NavigationLink(c.resumo) { CategoriaExamesView(categoria: c) }
                    }
                }.grupoStudio()
            }
        }
        .temaStudio()
        .task { await carregar() }
        .refreshable { await carregar() }
    }

    private func carregar() async {
        do {
            categorias = try await Painel.categoriasDeExames()
            erro = nil
        } catch {
            erro = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
        }
        carregou = true
    }
}

struct CategoriaExamesView: View {
    let categoria: CategoriaExames

    var body: some View {
        List {
            Section("\(categoria.total) \(categoria.total == 1 ? "exame" : "exames")") {
                ForEach(categoria.itens) { i in
                    Text(linha(i))
                }
            }.grupoStudio()
        }
        .temaStudio()
        .navigationTitle(categoria.grupo)
        .navigationBarTitleDisplayMode(.inline)
    }

    private func linha(_ i: ItemExame) -> String {
        var t = "\(i.nome): \(i.valor)"
        if !i.unidade.isEmpty { t += " \(i.unidade)" }
        t += ", \(i.situacao), em \(dataBR(i.dia))"
        if !i.referencia.isEmpty { t += ". Referência: \(i.referencia)" }
        if !i.anterior.isEmpty { t += ". Antes: \(i.anterior)" }
        return t + "."
    }
}
