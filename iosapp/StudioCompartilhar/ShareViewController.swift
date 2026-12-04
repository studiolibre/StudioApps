import UIKit
import UniformTypeIdentifiers

/// Extensão de compartilhamento: recebe PDFs e imagens de outros apps (Arquivos, Mail, Fotos, WhatsApp e outros) e os envia ao Studio Health,
/// que lê o documento do mesmo jeito que lê um adicionado dentro do app. A pessoa confere o que foi lido no app, antes de guardar.
/// O token do painel é lido do cofre (Keychain) compartilhado com o app; esta extensão não pede nem guarda credenciais.
final class ShareViewController: UIViewController {
    // Mesmos valores do app (Estado.swift); o teste do projeto confere que não divergem.
    private let servico = "io.studiolibre.studio"
    private let contaPainel = "token-painel"
    private let endereco = "https://health.studiolibre.io"

    private let mensagem = UILabel()
    private let botao = UIButton(type: .system)
    private let roda = UIActivityIndicatorView(style: .large)

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemBackground
        mensagem.numberOfLines = 0
        mensagem.textAlignment = .center
        mensagem.font = UIFont.preferredFont(forTextStyle: .body)
        mensagem.adjustsFontForContentSizeCategory = true
        mensagem.text = "Enviando ao Studio Health, aguarde."
        botao.setTitle("Concluir", for: .normal)
        botao.titleLabel?.font = UIFont.preferredFont(forTextStyle: .headline)
        botao.isHidden = true
        botao.addTarget(self, action: #selector(concluir), for: .touchUpInside)
        roda.startAnimating()
        roda.isAccessibilityElement = false
        let pilha = UIStackView(arrangedSubviews: [roda, mensagem, botao])
        pilha.axis = .vertical
        pilha.spacing = 20
        pilha.alignment = .center
        pilha.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(pilha)
        NSLayoutConstraint.activate([
            pilha.centerYAnchor.constraint(equalTo: view.safeAreaLayoutGuide.centerYAnchor),
            pilha.leadingAnchor.constraint(equalTo: view.layoutMarginsGuide.leadingAnchor),
            pilha.trailingAnchor.constraint(equalTo: view.layoutMarginsGuide.trailingAnchor),
        ])
        Task { await enviarTudo() }
    }

    @objc private func concluir() { extensionContext?.completeRequest(returningItems: []) }

    private func terminar(_ texto: String) {
        roda.stopAnimating()
        roda.isHidden = true
        mensagem.text = texto
        botao.isHidden = false
        UIAccessibility.post(notification: .screenChanged, argument: mensagem)
    }

    private func enviarTudo() async {
        guard let token = lerToken() else {
            terminar("Abra o app StudioLibre, entre no Studio Health e compartilhe o documento de novo.")
            return
        }
        let itens = (extensionContext?.inputItems as? [NSExtensionItem]) ?? []
        let provedores = itens.flatMap { $0.attachments ?? [] }
        var recebidos: [String] = []
        var falhas: [String] = []
        var motivo = ""
        for p in provedores {
            guard let tipo = tipoSuportado(p) else { continue }
            guard let (dados, nome) = await ler(p, tipo) else { falhas.append(p.suggestedName ?? "arquivo"); continue }
            do {
                try await enviar(dados, nome: nome, token: token)
                recebidos.append(nome)
            } catch let e as ErroEnvio {
                falhas.append(nome); motivo = e.texto
            } catch {
                falhas.append(nome)
            }
        }
        if recebidos.isEmpty && falhas.isEmpty {
            terminar("Compartilhe um PDF ou uma imagem para enviar ao Studio Health.")
            return
        }
        var texto = ""
        if !recebidos.isEmpty {
            texto += recebidos.count == 1 ? "Recebido no Studio Health: \(recebidos[0]). " : "Recebidos no Studio Health, \(recebidos.count) documentos: \(recebidos.joined(separator: "; ")). "
            texto += "Abra o app para conferir o que foi lido."
        }
        if !falhas.isEmpty {
            texto += (texto.isEmpty ? "" : " ") + (falhas.count == 1 ? "Não consegui enviar \(falhas[0])." : "Não consegui enviar \(falhas.count) documentos: \(falhas.joined(separator: "; ")).") + (motivo.isEmpty ? " Tente de novo." : " " + motivo)
        }
        terminar(texto)
    }

    private func tipoSuportado(_ p: NSItemProvider) -> String? {
        if p.hasItemConformingToTypeIdentifier(UTType.pdf.identifier) { return UTType.pdf.identifier }
        if p.hasItemConformingToTypeIdentifier(UTType.image.identifier) { return UTType.image.identifier }
        return nil
    }

    /// Lê o arquivo do provedor (a cópia temporária só existe dentro da chamada) e devolve os dados com um nome que tem extensão.
    private func ler(_ p: NSItemProvider, _ tipo: String) async -> (Data, String)? {
        await withCheckedContinuation { cont in
            p.loadFileRepresentation(forTypeIdentifier: tipo) { url, _ in
                guard let url = url, let dados = try? Data(contentsOf: url) else { cont.resume(returning: nil); return }
                let ext = url.pathExtension
                let base = p.suggestedName ?? url.deletingPathExtension().lastPathComponent
                let nome = (ext.isEmpty || base.lowercased().hasSuffix("." + ext.lowercased())) ? base : base + "." + ext
                cont.resume(returning: (dados, nome))
            }
        }
    }

    private struct ErroEnvio: Error { let texto: String }

    private func enviar(_ dados: Data, nome: String, token: String) async throws {
        guard dados.count <= 25 * 1024 * 1024 else { throw ErroEnvio(texto: "O arquivo passa de 25 MB.") }
        guard let url = URL(string: endereco + "/api/app/v1/documento") else { throw ErroEnvio(texto: "") }
        var pedido = URLRequest(url: url, timeoutInterval: 120)
        pedido.httpMethod = "POST"
        pedido.setValue("Bearer " + token, forHTTPHeaderField: "Authorization")
        pedido.setValue("application/octet-stream", forHTTPHeaderField: "Content-Type")
        pedido.setValue(nome.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? "documento", forHTTPHeaderField: "X-Studio-Nome")
        pedido.httpBody = dados
        let (corpo, resposta) = try await URLSession.shared.data(for: pedido)
        let codigo = (resposta as? HTTPURLResponse)?.statusCode ?? 0
        if codigo == 401 { throw ErroEnvio(texto: "Entre de novo no app StudioLibre.") }
        if codigo == 413 { throw ErroEnvio(texto: "O arquivo passa de 25 MB.") }
        if codigo == 400, let j = try? JSONSerialization.jsonObject(with: corpo) as? [String: Any], let m = j["motivo"] as? String { throw ErroEnvio(texto: m) }
        guard (200..<300).contains(codigo) else { throw ErroEnvio(texto: "") }
    }

    private func lerToken() -> String? {
        let consulta: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: servico,
            kSecAttrAccount as String: contaPainel,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        var item: CFTypeRef?
        guard SecItemCopyMatching(consulta as CFDictionary, &item) == errSecSuccess, let dados = item as? Data else { return nil }
        return String(data: dados, encoding: .utf8)
    }
}
