import Foundation
import UIKit

/// Relatórios do Studio Health, lidos do painel (somente leitura, com o token de consulta do app).
struct RelatorioApp: Decodable {
    let titulo: String
    let texto: String
    let gerado: String?
}

struct ContaApp: Decodable {
    struct Servico: Decodable { let chave: String; let nome: String }
    let nome: String
    let email: String
    let papel: String
    let servicos: [Servico]
}

enum Painel {
    typealias Secao = (chave: String, titulo: String)
    /// Abas e subabas, na mesma ordem do painel web (a chave é a da API do painel). Subabas ficam no topo de cada aba.
    static let resumo: [Secao] = [("hoje", "Hoje"), ("semana", "Semana"), ("tendencias", "Tendências")]
    static let medidas: [Secao] = [("sono", "Sono"), ("recuperacao", "Recuperação"), ("atividade", "Atividade"), ("treinos", "Treinos"), ("coracao", "Coração")]
    static let acompanhamento: [Secao] = [("alertas", "Alertas")]

    /// Entrada com a mesma senha e o mesmo código de seis dígitos do painel web. O servidor devolve um token de app, guardado no Keychain.
    static func entrar(senha: String, codigo: String) async throws {
        guard let url = URL(string: Estado.enderecoPainelPadrao + "/api/app/v1/entrar") else { throw ErroPainel.formato }
        var pedido = URLRequest(url: url, timeoutInterval: 30)
        pedido.httpMethod = "POST"
        pedido.setValue("application/json", forHTTPHeaderField: "Content-Type")
        let nome = await UIDevice.current.name
        pedido.httpBody = try JSONSerialization.data(withJSONObject: ["senha": senha, "codigo": codigo, "aparelho": nome])
        let (dados, resposta) = try await URLSession.shared.data(for: pedido)
        let c = (resposta as? HTTPURLResponse)?.statusCode ?? 0
        if c == 401 { throw ErroPainel.entradaRecusada }
        if c == 429 { throw ErroPainel.tentativasDemais }
        if c == 404 { throw ErroPainel.indisponivel }
        guard (200..<300).contains(c) else { throw ErroPainel.servidor(c) }
        guard let j = try? JSONSerialization.jsonObject(with: dados) as? [String: Any], let t = j["token"] as? String else { throw ErroPainel.formato }
        let estado = await Estado.compartilhado
        guard await estado.salvarTokenPainel(t) else { throw ErroPainel.formato }
    }

    /// Revoga no servidor o token deste aparelho (melhor esforço; a saída local acontece de qualquer jeito).
    static func sair() async {
        guard let token = await Estado.compartilhado.tokenPainel, let url = URL(string: Estado.enderecoPainelPadrao + "/api/app/v1/sair") else { return }
        var pedido = URLRequest(url: url, timeoutInterval: 15)
        pedido.httpMethod = "POST"
        pedido.setValue("Bearer " + token, forHTTPHeaderField: "Authorization")
        _ = try? await URLSession.shared.data(for: pedido)
    }

    static func conta() async throws -> ContaApp {
        let estado = await Estado.compartilhado
        guard let token = await estado.tokenPainel else { throw ErroPainel.semToken }
        guard let url = URL(string: Estado.enderecoPainelPadrao + "/api/app/v1/conta") else { throw ErroPainel.formato }
        var pedido = URLRequest(url: url, timeoutInterval: 30)
        pedido.setValue("Bearer " + token, forHTTPHeaderField: "Authorization")
        let (dados, resposta) = try await URLSession.shared.data(for: pedido)
        let codigo = (resposta as? HTTPURLResponse)?.statusCode ?? 0
        if codigo == 401 { throw ErroPainel.tokenRecusado }
        guard (200..<300).contains(codigo) else { throw ErroPainel.servidor(codigo) }
        guard let c = try? JSONDecoder().decode(ContaApp.self, from: dados) else { throw ErroPainel.formato }
        return c
    }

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
    case semToken, tokenRecusado, indisponivel, servidor(Int), formato, entradaRecusada, tentativasDemais

    var errorDescription: String? {
        switch self {
        case .semToken: return "Entre com a sua senha e o código do autenticador para ver os relatórios."
        case .tokenRecusado: return "O servidor não reconheceu este aparelho. Entre de novo com a senha e o código do autenticador."
        case .indisponivel: return "Este relatório não está disponível no servidor agora."
        case .servidor(let c): return "O servidor não respondeu como esperado (código \(c)). Tente de novo mais tarde."
        case .entradaRecusada: return "Senha ou código incorretos. O código muda a cada 30 segundos: use o código atual."
        case .tentativasDemais: return "Tentativas demais. Aguarde 15 minutos e tente de novo."
        case .formato: return "A resposta do servidor não pôde ser lida. Tente de novo mais tarde."
        }
    }
}
