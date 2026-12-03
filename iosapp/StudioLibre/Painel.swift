import Foundation

/// Relatórios do Studio Health, lidos do painel (somente leitura, com o token de consulta do app).
struct RelatorioApp: Decodable {
    let titulo: String
    let texto: String
    let gerado: String?
}

enum Painel {
    /// Seções na ordem das telas: a chave é a mesma da API do painel.
    static let medidas: [(chave: String, titulo: String)] = [
        ("hoje", "Hoje"), ("semana", "Semana"), ("tendencias", "Tendências"), ("sono", "Sono"),
        ("atividade", "Atividade"), ("recuperacao", "Recuperação"), ("coracao", "Coração"), ("treinos", "Treinos"),
    ]

    static func buscar(_ chave: String, dias: Int = 30) async throws -> RelatorioApp {
        let estado = await Estado.compartilhado
        guard let token = await estado.tokenPainel else { throw ErroPainel.semToken }
        guard var partes = URLComponents(string: Estado.enderecoPainelPadrao + "/api/app/v1/" + chave) else { throw ErroPainel.formato }
        partes.queryItems = [URLQueryItem(name: "dias", value: String(dias))]
        guard let url = partes.url, url.scheme == "https" else { throw ErroPainel.formato }
        var pedido = URLRequest(url: url, timeoutInterval: 30)
        pedido.setValue("Bearer " + token, forHTTPHeaderField: "Authorization")
        pedido.setValue("application/json", forHTTPHeaderField: "Accept")
        let (dados, resposta) = try await URLSession.shared.data(for: pedido)
        let codigo = (resposta as? HTTPURLResponse)?.statusCode ?? 0
        if codigo == 401 { throw ErroPainel.tokenRecusado }
        if codigo == 404 { throw ErroPainel.indisponivel }
        guard (200..<300).contains(codigo) else { throw ErroPainel.servidor(codigo) }
        guard let r = try? JSONDecoder().decode(RelatorioApp.self, from: dados) else { throw ErroPainel.formato }
        return r
    }
}

enum ErroPainel: LocalizedError {
    case semToken, tokenRecusado, indisponivel, servidor(Int), formato

    var errorDescription: String? {
        switch self {
        case .semToken: return "Informe o token do painel em Ajustes para ver os relatórios."
        case .tokenRecusado: return "O servidor não aceitou o token do painel. Confira em Ajustes."
        case .indisponivel: return "Este relatório não está disponível no servidor agora."
        case .servidor(let c): return "O servidor não respondeu como esperado (código \(c)). Tente de novo mais tarde."
        case .formato: return "A resposta do servidor não pôde ser lida. Tente de novo mais tarde."
        }
    }
}
