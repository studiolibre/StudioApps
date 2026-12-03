import Foundation
import Security

/// Guarda o token no Keychain (nunca em UserDefaults).
enum Cofre {
    private static let servico = "io.studiolibre.studio"
    private static let conta = "token-saude"

    static func ler() -> String? {
        let consulta: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: servico,
            kSecAttrAccount as String: conta,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        var item: CFTypeRef?
        guard SecItemCopyMatching(consulta as CFDictionary, &item) == errSecSuccess,
              let dados = item as? Data else { return nil }
        return String(data: dados, encoding: .utf8)
    }

    @discardableResult
    static func gravar(_ valor: String) -> Bool {
        apagar()
        let item: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: servico,
            kSecAttrAccount as String: conta,
            // Disponível depois do primeiro desbloqueio: o envio em segundo plano precisa ler com o aparelho bloqueado.
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly,
            kSecValueData as String: Data(valor.utf8),
        ]
        return SecItemAdd(item as CFDictionary, nil) == errSecSuccess
    }

    static func apagar() {
        let consulta: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: servico,
            kSecAttrAccount as String: conta,
        ]
        SecItemDelete(consulta as CFDictionary)
    }
}

@MainActor
final class Estado: ObservableObject {
    static let compartilhado = Estado()
    static let enderecoPadrao = "https://flows.studiolibre.io/webhook/studio-saude"

    private let padroes = UserDefaults.standard

    @Published var endereco: String { didSet { padroes.set(endereco, forKey: "endereco") } }
    @Published var envioAutomatico: Bool { didSet { padroes.set(envioAutomatico, forKey: "automatico") } }
    @Published var avisos: Bool { didSet { padroes.set(avisos, forKey: "avisos") } }
    @Published private(set) var temToken: Bool
    @Published var ultimoEnvio: Date? { didSet { padroes.set(ultimoEnvio, forKey: "ultimoEnvio") } }
    @Published var mensagem: String?
    @Published var erro: String?
    @Published var enviando = false
    @Published var permissaoPedida: Bool { didSet { padroes.set(permissaoPedida, forKey: "permissaoPedida") } }

    private init() {
        endereco = padroes.string(forKey: "endereco") ?? Estado.enderecoPadrao
        envioAutomatico = padroes.bool(forKey: "automatico")
        avisos = padroes.bool(forKey: "avisos")
        permissaoPedida = padroes.bool(forKey: "permissaoPedida")
        ultimoEnvio = padroes.object(forKey: "ultimoEnvio") as? Date
        temToken = Cofre.ler() != nil
    }

    var token: String? { Cofre.ler() }

    /// Aceita só o que parece um token: sem espaços nem quebras de linha e com tamanho razoável.
    func salvarToken(_ bruto: String) -> Bool {
        let t = bruto.trimmingCharacters(in: .whitespacesAndNewlines)
        guard t.count >= 16, t.count <= 256, t.rangeOfCharacter(from: .whitespacesAndNewlines) == nil else { return false }
        guard Cofre.gravar(t) else { return false }
        temToken = true
        erro = nil
        return true
    }

    func removerToken() {
        Cofre.apagar()
        temToken = false
        envioAutomatico = false
    }

    var conectado: Bool { temToken && URL(string: endereco)?.scheme == "https" }
}
