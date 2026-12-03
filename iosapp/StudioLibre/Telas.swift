import SwiftUI
import UIKit

/// Abas principais embaixo (no máximo 5). Ajustes é um botão no topo, nunca uma aba.
struct RaizView: View {
    var body: some View {
        TabView {
            NavigationStack { ResumoView() }
                .tabItem { Label("Resumo", systemImage: "house") }
            NavigationStack { SaudeView() }
                .tabItem { Label("Saúde", systemImage: "heart") }
        }
    }
}

struct BotaoAjustes: View {
    var body: some View {
        NavigationLink(destination: AjustesView()) {
            Image(systemName: "gearshape")
        }
        .accessibilityLabel("Ajustes")
    }
}

struct ResumoView: View {
    @EnvironmentObject private var estado: Estado

    var body: some View {
        Form {
            Section("Conexão") {
                Text(estado.conectado ? "Conectado" : "Não conectado")
                if let data = estado.ultimoEnvio {
                    Text("Último envio: \(data.formatted(date: .abbreviated, time: .shortened))")
                } else {
                    Text("Nenhum envio feito ainda.")
                }
                if !estado.conectado {
                    Text("Informe o token de acesso em Ajustes para começar.")
                }
            }
            if let erro = estado.erro {
                Section("Alerta") {
                    Text(erro).foregroundColor(.red)
                }
            }
            if let mensagem = estado.mensagem {
                Section {
                    Text(mensagem)
                }
            }
            Section("Enviar dados") {
                Button(estado.enviando ? "Enviando, aguarde" : "Enviar agora") {
                    Task { await Envio.sincronizar(origem: .manual) }
                }
                .disabled(estado.enviando || !estado.conectado)
            }
        }
        .navigationTitle("Resumo")
        .toolbar { ToolbarItem(placement: .navigationBarTrailing) { BotaoAjustes() } }
    }
}

struct SaudeView: View {
    @EnvironmentObject private var estado: Estado
    @State private var linhas: [(String, String)] = []
    @State private var aviso: String?

    var body: some View {
        Form {
            Section("Acesso ao app Saúde") {
                Button(estado.permissaoPedida ? "Rever permissões" : "Permitir leitura dos dados") {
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
            if let aviso = aviso {
                Section("Alerta") { Text(aviso).foregroundColor(.red) }
            }
            Section("Hoje") {
                if linhas.isEmpty {
                    Text("Sem dados para mostrar. Permita a leitura do app Saúde e use o relógio ou o iPhone por algumas horas.")
                } else {
                    ForEach(linhas, id: \.0) { rotulo, valor in
                        LabeledContent(rotulo, value: valor)
                    }
                }
            }
            Text("O StudioLibre não substitui um profissional de saúde.")
                .font(.footnote)
        }
        .navigationTitle("Saúde")
        .toolbar { ToolbarItem(placement: .navigationBarTrailing) { BotaoAjustes() } }
        .task { await recarregar() }
        .refreshable { await recarregar() }
    }

    private func recarregar() async {
        guard estado.permissaoPedida else { return }
        linhas = await Saude.compartilhado.resumoDeHoje()
    }
}

struct AjustesView: View {
    @EnvironmentObject private var estado: Estado
    @State private var confirmarRemocao = false
    @State private var avisoToken: String?
    @State private var rascunhoEndereco = ""

    var body: some View {
        Form {
            Section("Acesso") {
                Text(estado.temToken ? "Token salvo neste aparelho." : "Nenhum token salvo.")
                Button("Usar o token da área de transferência") {
                    let texto = UIPasteboard.general.string ?? ""
                    if estado.salvarToken(texto) {
                        avisoToken = "Token salvo."
                    } else {
                        avisoToken = "O conteúdo copiado não parece um token. Copie o token de novo e tente outra vez."
                    }
                }
                if estado.temToken {
                    Button("Remover token", role: .destructive) { confirmarRemocao = true }
                }
                if let avisoToken = avisoToken {
                    Text(avisoToken)
                }
            }
            Section("Servidor") {
                TextField("Endereço de envio", text: $rascunhoEndereco)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled(true)
                    .keyboardType(.URL)
                Button("Salvar endereço") {
                    let t = rascunhoEndereco.trimmingCharacters(in: .whitespacesAndNewlines)
                    if URL(string: t)?.scheme == "https" {
                        estado.endereco = t
                        avisoToken = "Endereço salvo."
                    } else {
                        avisoToken = "O endereço precisa começar com https://."
                    }
                }
                Button("Restaurar o endereço padrão") {
                    estado.endereco = Estado.enderecoPadrao
                    rascunhoEndereco = Estado.enderecoPadrao
                }
            }
            Section("Ajuda") {
                Text("O app lê os dados do app Saúde deste aparelho e os envia ao seu StudioLibre. A leitura é só de consulta: nada é gravado no app Saúde.")
                Text("Para tirar o acesso, remova o token ou retire a permissão em Ajustes do iPhone, Saúde, Acesso a Dados e Aparelhos.")
            }
            Section {
                Text("© \(Calendar.current.component(.year, from: Date())) StudioLibre. Todos os direitos reservados.")
                    .font(.footnote)
            }
        }
        .navigationTitle("Ajustes")
        .onAppear { rascunhoEndereco = estado.endereco }
        .toolbar(.hidden, for: .tabBar)
        .confirmationDialog("Remover o token deste aparelho? O envio dos dados para até você informar um token de novo.",
                            isPresented: $confirmarRemocao, titleVisibility: .visible) {
            Button("Remover token", role: .destructive) {
                estado.removerToken()
                Saude.compartilhado.pararObservadores()
                avisoToken = "Token removido."
            }
            Button("Cancelar", role: .cancel) {}
        }
    }
}
