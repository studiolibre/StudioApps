import SwiftUI
import Charts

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
    let refMin: Double?
    let refMax: Double?
    let resumo: String
    let subgrupo: String?
    var id: String { chave }
    enum CodingKeys: String, CodingKey { case chave, nome, valor, unidade, sinal, situacao, dia, referencia, anterior, pontos, resumo, subgrupo, refMin = "ref_min", refMax = "ref_max" }
}

struct CategoriaExames: Decodable, Identifiable {
    let grupo: String
    let total: Int
    let fora: Int
    let itens: [ItemExame]
    let notas: [String]?
    var id: String { grupo }

    /// Itens na ordem do servidor, repartidos por subgrupo (um só bloco sem título quando a categoria não tem subgrupos).
    var blocos: [(titulo: String, itens: [ItemExame])] {
        var saida: [(titulo: String, itens: [ItemExame])] = []
        for i in itens {
            let t = i.subgrupo ?? ""
            if let k = saida.firstIndex(where: { $0.titulo == t }) { saida[k].itens.append(i) } else { saida.append((t, [i])) }
        }
        return saida
    }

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
            if let notas = categoria.notas, !notas.isEmpty {
                Section("Resumo") {
                    ForEach(notas, id: \.self) { Text($0) }
                }.grupoStudio()
            }
            ForEach(Array(categoria.blocos.enumerated()), id: \.offset) { _, bloco in
                Section(bloco.titulo.isEmpty || categoria.blocos.count == 1 ? "\(categoria.total) \(categoria.total == 1 ? "exame" : "exames")" : bloco.titulo) {
                    ForEach(bloco.itens) { i in
                        if i.pontos.count >= 2 {
                            NavigationLink(linha(i)) { ExameDetalheView(item: i, linha: linha(i)) }
                        } else {
                            Text(linha(i))
                        }
                    }
                }.grupoStudio()
            }
        }
        .temaStudio()
        .navigationTitle(categoria.grupo)
        .navigationBarTitleDisplayMode(.inline)
    }

    func linha(_ i: ItemExame) -> String {
        var t = "\(i.nome): \(i.valor)"
        if !i.unidade.isEmpty { t += " \(i.unidade)" }
        t += ", \(i.situacao), em \(dataBR(i.dia))"
        if !i.referencia.isEmpty { t += ". Referência: \(i.referencia)" }
        if !i.anterior.isEmpty { t += ". Antes: \(i.anterior)" }
        return t + "."
    }
}

/// Evolução de um exame: resumo em texto (feito por regra) e gráfico dos resultados, com a faixa de referência quando o laboratório informou uma só.
struct ExameDetalheView: View {
    let item: ItemExame
    let linha: String

    private static let formato: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        return f
    }()

    var body: some View {
        List {
            Section("Evolução") {
                TextoResumo(base: item.resumo)
                Chart {
                    ForEach(Array(item.pontos.enumerated()), id: \.offset) { _, p in
                        if let d = Self.formato.date(from: p.dia) {
                            LineMark(x: .value("Dia", d), y: .value(item.nome, p.valor)).foregroundStyle(Cor.acento)
                            PointMark(x: .value("Dia", d), y: .value(item.nome, p.valor)).foregroundStyle(Cor.acento)
                        }
                    }
                    if let m = item.refMin { RuleMark(y: .value("Referência mínima", m)).foregroundStyle(Cor.acento.opacity(0.5)).lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 3])) }
                    if let m = item.refMax { RuleMark(y: .value("Referência máxima", m)).foregroundStyle(Cor.acento.opacity(0.5)).lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 3])) }
                }
                .chartYAxisLabel(item.unidade.isEmpty ? item.nome : item.unidade)
                .frame(height: 200)
            }.grupoStudio()
        }
        .temaStudio()
        .navigationTitle(item.nome)
        .navigationBarTitleDisplayMode(.inline)
    }
}
