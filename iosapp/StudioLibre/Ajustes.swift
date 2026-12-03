import SwiftUI
import UIKit

/// Ajustes: botão no topo, nunca aba. As subabas ficam no topo da tela: Acesso, Dados, Avisos e Ajuda (Ajuda por último).
struct AjustesView: View {
    @State private var atual = 0
    private let titulos = ["Acesso", "Dados", "Avisos", "Ajuda"]

    var body: some View {
        SubabasView(titulos: titulos, atual: $atual) { i in
            switch i {
            case 0: AcessoView()
            case 1: DadosView()
            case 2: AvisosView()
            default: AjudaView()
            }
        }
        .navigationTitle("Ajustes")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.hidden, for: .tabBar)
    }
}

/// Um campo de token: cola da área de transferência ou digita; aceita o texto com "Bearer", aspas ou quebra de linha.
struct TokenGrupo: View {
    let titulo: String
    let salvo: Bool
    let salvar: (String) -> Bool
    let remover: () -> Void
    let confirmacao: String

    @State private var digitado = ""
    @State private var aviso: String?
    @State private var confirmar = false

    var body: some View {
        Section(titulo) {
            Text(salvo ? "Token salvo neste aparelho." : "Nenhum token salvo.")
            Button("Usar o token da área de transferência") {
                if salvar(UIPasteboard.general.string ?? "") {
                    dizer("Token salvo.")
                } else {
                    dizer("A área de transferência está vazia ou não tem um token. Copie o token de novo ou digite abaixo.")
                }
            }
            SecureField("Token", text: $digitado)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled(true)
                .textContentType(.password)
            Button("Salvar token digitado") {
                if salvar(digitado) {
                    digitado = ""
                    dizer("Token salvo.")
                } else {
                    dizer("O token precisa ter ao menos 16 caracteres, sem espaços. Confira e tente de novo.")
                }
            }
            .disabled(digitado.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            if salvo {
                Button("Remover token", role: .destructive) { confirmar = true }
                    .confirmationDialog(confirmacao, isPresented: $confirmar, titleVisibility: .visible) {
                        Button("Remover token", role: .destructive) { remover(); dizer("Token removido.") }
                        Button("Cancelar", role: .cancel) {}
                    }
            }
            if let aviso = aviso { Text(aviso) }
        }
    }

    private func dizer(_ texto: String) {
        aviso = texto
        anunciar(texto)
    }
}

struct AcessoView: View {
    @EnvironmentObject private var estado: Estado

    var body: some View {
        Form {
            TokenGrupo(titulo: "Envio de dados", salvo: estado.temToken,
                       salvar: { estado.salvarToken($0) },
                       remover: {
                           estado.removerToken()
                           Saude.compartilhado.pararObservadores()
                           Avisos.cancelarTodos()
                       },
                       confirmacao: "Remover o token de envio deste aparelho? O envio dos dados para até você informar um token de novo.")
            TokenGrupo(titulo: "Relatórios (avançado: o app já entra com senha e código)", salvo: estado.temTokenPainel,
                       salvar: { estado.salvarTokenPainel($0) },
                       remover: { estado.removerTokenPainel() },
                       confirmacao: "Remover o token dos relatórios deste aparelho? As telas de Resumo, Medidas e Acompanhamento deixam de mostrar os relatórios.")
            ServidorGrupo()
        }
    }
}

struct ServidorGrupo: View {
    @EnvironmentObject private var estado: Estado
    @State private var rascunho = ""
    @State private var aviso: String?

    private var limpo: String { rascunho.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var valido: Bool { URL(string: limpo)?.scheme == "https" }

    var body: some View {
        Section("Servidor") {
            TextField("Endereço de envio", text: $rascunho)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled(true)
                .keyboardType(.URL)
            Button("Salvar endereço") {
                estado.endereco = limpo
                dizer("Endereço salvo.")
            }
            .disabled(limpo == estado.endereco || !valido)
            Button("Restaurar o endereço padrão") {
                estado.endereco = Estado.enderecoPadrao
                rascunho = Estado.enderecoPadrao
                dizer("Endereço padrão restaurado.")
            }
            .disabled(estado.endereco == Estado.enderecoPadrao && limpo == Estado.enderecoPadrao)
            if !limpo.isEmpty && !valido { Text("O endereço precisa começar com https://.") }
            if let aviso = aviso { Text(aviso) }
        }
        .onAppear { rascunho = estado.endereco }
    }

    private func dizer(_ texto: String) { aviso = texto; anunciar(texto) }
}

/// Conexão, permissões do app Saúde, envio automático e leitura de hoje neste aparelho.
struct DadosView: View {
    @EnvironmentObject private var estado: Estado
    @State private var linhas: [(String, String)] = []
    @State private var aviso: String?

    var body: some View {
        Form {
            Section("Conexão") {
                Text(estado.conectado ? "Conectado" : "Não conectado")
                if let data = estado.ultimoEnvio {
                    Text("Último envio: \(data.formatted(date: .abbreviated, time: .shortened))")
                } else {
                    Text("Nenhum envio feito ainda.")
                }
                if !estado.conectado { Text("Informe o token de envio na subaba Acesso para começar.") }
            }
            if let erro = estado.erro {
                Section("Alerta") { Text(erro).foregroundColor(.red) }
            }
            if let mensagem = estado.mensagem { Section { Text(mensagem) } }
            Section("Envio") {
                Button(estado.enviando ? "Enviando, aguarde" : "Enviar agora") {
                    Task { await Envio.sincronizar(origem: .manual) }
                }
                .disabled(estado.enviando || !estado.conectado)
                Button(estado.permissaoPedida ? "Rever permissões do app Saúde" : "Permitir leitura dos dados") {
                    Task {
                        do {
                            try await Saude.compartilhado.pedirPermissao()
                            estado.permissaoPedida = true
                            aviso = nil
                            await recarregar()
                        } catch {
                            aviso = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
                        }
                    }
                }
                Toggle("Enviar automaticamente em segundo plano", isOn: Binding(
                    get: { estado.envioAutomatico },
                    set: { ligar in
                        estado.envioAutomatico = ligar
                        if ligar { Saude.compartilhado.iniciarObservadores() } else { Saude.compartilhado.pararObservadores() }
                    }))
                    .disabled(!estado.conectado || !estado.permissaoPedida)
            }
            if let aviso = aviso { Section("Alerta") { Text(aviso).foregroundColor(.red) } }
            Section("Hoje neste aparelho") {
                if linhas.isEmpty {
                    Text("Sem dados para mostrar. Permita a leitura do app Saúde e use o relógio ou o iPhone por algumas horas.")
                } else {
                    ForEach(linhas, id: \.0) { rotulo, valor in LabeledContent(rotulo, value: valor) }
                }
            }
            Text("O StudioLibre não substitui um profissional de saúde.").font(.footnote)
        }
        // O aviso de resultado some sozinho depois de alguns segundos.
        .task(id: estado.mensagem) {
            guard estado.mensagem != nil else { return }
            try? await Task.sleep(nanoseconds: 5_000_000_000)
            estado.mensagem = nil
        }
        .task {
            // Tipos de dado acrescentados em versões novas: o iOS só mostra a folha de permissão para o que ainda não foi pedido.
            if estado.permissaoPedida { try? await Saude.compartilhado.pedirPermissao() }
            await recarregar()
        }
        .refreshable { await recarregar() }
        .onDisappear { estado.mensagem = nil }
    }

    private func recarregar() async {
        guard estado.permissaoPedida else { return }
        linhas = await Saude.compartilhado.resumoDeHoje()
    }
}

struct AvisosView: View {
    @EnvironmentObject private var estado: Estado
    @State private var aviso: String?

    var body: some View {
        Form {
            Section("Avisos") {
                Toggle("Avisar se o envio falhar ou parar", isOn: Binding(
                    get: { estado.avisos },
                    set: { ligar in
                        if ligar {
                            Task {
                                if await Avisos.pedirPermissao() {
                                    estado.avisos = true
                                    await Avisos.agendarParado()
                                    dizer("Avisos ligados.")
                                } else {
                                    estado.avisos = false
                                    dizer("O iPhone não permitiu notificações. Libere em Ajustes do iPhone, Notificações, StudioLibre.")
                                }
                            }
                        } else {
                            estado.avisos = false
                            Avisos.cancelarTodos()
                            dizer("Avisos desligados.")
                        }
                    }))
                if let aviso = aviso { Text(aviso) }
            }
        }
    }

    private func dizer(_ texto: String) { aviso = texto; anunciar(texto) }
}

struct AjudaView: View {
    var body: some View {
        Form {
            Section("Ajuda") {
                Text("O app lê os dados do app Saúde deste aparelho e os envia ao seu StudioLibre. A leitura é só de consulta: nada é gravado no app Saúde.")
                Text("Para tirar o acesso, remova o token ou retire a permissão em Ajustes do iPhone, Saúde, Acesso a Dados e Aparelhos.")
            }
            Section("Versão") {
                let v = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "?"
                let c = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "?"
                Text("Versão \(v), compilação \(c)")
            }
            Section {
                Text("© \(Calendar.current.component(.year, from: Date())) StudioLibre. Todos os direitos reservados.").font(.footnote)
            }
        }
    }
}
