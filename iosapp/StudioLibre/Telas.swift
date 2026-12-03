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
            NavigationStack { MedidasView() }
                .tabItem { Label("Medidas", systemImage: "chart.line.uptrend.xyaxis") }
            NavigationStack { RelatorioView(chave: "alertas", titulo: "Alertas") }
                .tabItem { Label("Alertas", systemImage: "bell") }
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

/// Lista dos relatórios do Studio Health; cada item abre o texto do relatório.
struct MedidasView: View {
    var body: some View {
        List(Painel.medidas, id: \.chave) { item in
            NavigationLink(item.titulo) { RelatorioView(chave: item.chave, titulo: item.titulo) }
        }
        .navigationTitle("Medidas")
        .toolbar { ToolbarItem(placement: .navigationBarTrailing) { BotaoAjustes() } }
    }
}

/// Um relatório do painel, em parágrafos que o leitor de tela percorre um a um.
struct RelatorioView: View {
    @EnvironmentObject private var estado: Estado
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
                ForEach(Array(paragrafos(r.texto).enumerated()), id: \.offset) { _, p in
                    Text(p).textSelection(.enabled)
                }
                Text("O StudioLibre não substitui um profissional de saúde.").font(.footnote)
            } else if erro == nil {
                Text(carregando ? "Carregando." : "Puxe para atualizar.")
            }
        }
        .navigationTitle(titulo)
        .toolbar { ToolbarItem(placement: .navigationBarTrailing) { BotaoAjustes() } }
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
            UIAccessibility.post(notification: .announcement, argument: texto)
        }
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
        // O aviso de resultado some sozinho depois de alguns segundos; o horário do último envio fica na tela.
        .task(id: estado.mensagem) {
            guard estado.mensagem != nil else { return }
            try? await Task.sleep(nanoseconds: 5_000_000_000)
            estado.mensagem = nil
        }
        .onDisappear { estado.mensagem = nil }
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
        .task {
            // Tipos de dado acrescentados em versões novas: o iOS só mostra a folha de permissão para o que ainda não foi pedido.
            if estado.permissaoPedida { try? await Saude.compartilhado.pedirPermissao() }
            await recarregar()
        }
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
    @State private var avisoEndereco: String?
    @State private var avisoAvisos: String?
    @State private var avisoPainel: String?
    @State private var confirmarRemocaoPainel = false
    @State private var rascunhoEndereco = ""

    private var rascunhoLimpo: String { rascunhoEndereco.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var enderecoValido: Bool { URL(string: rascunhoLimpo)?.scheme == "https" }
    private var enderecoMudou: Bool { rascunhoLimpo != estado.endereco }

    var body: some View {
        Form {
            Section("Acesso") {
                Text(estado.temToken ? "Token salvo neste aparelho." : "Nenhum token salvo.")
                Button("Usar o token da área de transferência") {
                    let texto = UIPasteboard.general.string ?? ""
                    if estado.salvarToken(texto) {
                        dizer(&avisoToken, "Token salvo.")
                    } else {
                        dizer(&avisoToken, "O conteúdo copiado não parece um token. Copie o token de novo e tente outra vez.")
                    }
                }
                if estado.temToken {
                    Button("Remover token", role: .destructive) { confirmarRemocao = true }
                }
                if let avisoToken = avisoToken { Text(avisoToken) }
            }
            Section("Relatórios") {
                Text(estado.temTokenPainel ? "Token do painel salvo neste aparelho." : "Nenhum token do painel salvo.")
                Button("Usar o token do painel da área de transferência") {
                    if estado.salvarTokenPainel(UIPasteboard.general.string ?? "") {
                        dizer(&avisoPainel, "Token do painel salvo.")
                    } else {
                        dizer(&avisoPainel, "O conteúdo copiado não parece um token. Copie o token de novo e tente outra vez.")
                    }
                }
                if estado.temTokenPainel {
                    Button("Remover token do painel", role: .destructive) { confirmarRemocaoPainel = true }
                        .confirmationDialog("Remover o token do painel deste aparelho? As telas de Medidas e Alertas deixam de mostrar os relatórios.",
                                            isPresented: $confirmarRemocaoPainel, titleVisibility: .visible) {
                            Button("Remover token do painel", role: .destructive) {
                                estado.removerTokenPainel()
                                dizer(&avisoPainel, "Token do painel removido.")
                            }
                            Button("Cancelar", role: .cancel) {}
                        }
                }
                if let avisoPainel = avisoPainel { Text(avisoPainel) }
            }
            Section("Servidor") {
                TextField("Endereço de envio", text: $rascunhoEndereco)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled(true)
                    .keyboardType(.URL)
                Button("Salvar endereço") {
                    estado.endereco = rascunhoLimpo
                    dizer(&avisoEndereco, "Endereço salvo.")
                }
                .disabled(!enderecoMudou || !enderecoValido)
                Button("Restaurar o endereço padrão") {
                    estado.endereco = Estado.enderecoPadrao
                    rascunhoEndereco = Estado.enderecoPadrao
                    dizer(&avisoEndereco, "Endereço padrão restaurado.")
                }
                .disabled(estado.endereco == Estado.enderecoPadrao && rascunhoLimpo == Estado.enderecoPadrao)
                if !rascunhoLimpo.isEmpty && !enderecoValido {
                    Text("O endereço precisa começar com https://.")
                }
                if let avisoEndereco = avisoEndereco { Text(avisoEndereco) }
            }
            Section("Avisos") {
                Toggle("Avisar se o envio falhar ou parar", isOn: Binding(
                    get: { estado.avisos },
                    set: { ligar in
                        if ligar {
                            Task {
                                if await Avisos.pedirPermissao() {
                                    estado.avisos = true
                                    await Avisos.agendarParado()
                                    dizer(&avisoAvisos, "Avisos ligados.")
                                } else {
                                    estado.avisos = false
                                    dizer(&avisoAvisos, "O iPhone não permitiu notificações. Libere em Ajustes do iPhone, Notificações, StudioLibre.")
                                }
                            }
                        } else {
                            estado.avisos = false
                            Avisos.cancelarTodos()
                            dizer(&avisoAvisos, "Avisos desligados.")
                        }
                    }))
                if let avisoAvisos = avisoAvisos { Text(avisoAvisos) }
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
                Avisos.cancelarTodos()
                dizer(&avisoToken, "Token removido.")
            }
            Button("Cancelar", role: .cancel) {}
        }
    }

    /// Mostra o resultado na tela e o anuncia ao leitor de tela.
    private func dizer(_ destino: inout String?, _ texto: String) {
        destino = texto
        UIAccessibility.post(notification: .announcement, argument: texto)
    }
}
