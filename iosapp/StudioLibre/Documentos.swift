import SwiftUI
import UIKit
import UniformTypeIdentifiers
import VisionKit

/// Prontuário: exames, consultas, receitas e documentos. Os documentos entram pela câmera (digitalização) ou por um arquivo do aparelho.
struct ProntuarioView: View {
    @State private var atual = 0
    private let secoes: [Painel.Secao] = Painel.prontuario

    var body: some View {
        SubabasView(titulos: secoes.map { $0.titulo } + ["Documentos"], atual: $atual) { i in
            if i < secoes.count && secoes[i].chave == "exames" {
                ExamesView()
            } else if i < secoes.count {
                RelatorioView(chave: secoes[i].chave, titulo: secoes[i].titulo).id(secoes[i].chave)
            } else {
                DocumentosView()
            }
        }
        .navigationTitle("Prontuário")
        .navigationBarTitleDisplayMode(.inline)
        .topoPadrao()
    }
}

/// Adicionar um documento e ver os já recebidos.
struct DocumentosView: View {
    @State private var camera = false
    @State private var arquivo = false
    @State private var enviando = false
    @State private var aviso: String?
    @State private var erro: String?
    @State private var confirmados: [DocumentoConfirmado] = []
    @State private var verConfirmados = false
    @State private var aConferir: [DocumentoAConferir] = []
    @State private var descartados: [DocumentoDescartado] = []
    @State private var idConferir: Int?
    @State private var abrirConferir = false

    var body: some View {
        List {
            Section("Adicionar documento") {
                if VNDocumentCameraViewController.isSupported {
                    Button("Digitalizar com a câmera") { camera = true }.botaoStudio(.principal).disabled(enviando)
                }
                Button("Escolher um arquivo") { arquivo = true }.botaoStudio(.secundario).disabled(enviando)
                if enviando { Text("Adicionando, aguarde.") }
                if let aviso = aviso { Text(aviso) }
                if let erro = erro { Text(erro).foregroundColor(Cor.erro) }
            }.grupoStudio()
            Section("Recebidos") {
                if confirmados.isEmpty && aConferir.isEmpty && descartados.isEmpty {
                    Text("Nenhum documento recebido ainda. Adicione um exame, uma receita ou um encaminhamento; o StudioLibre lê o documento e avisa quando houver o que conferir.")
                } else {
                    // Documento que aguarda conferência: uma linha de texto e, logo abaixo, o botão Conferir.
                    ForEach(aConferir) { d in
                        VStack(alignment: .leading, spacing: 8) {
                            Text("\(Self.rotulo(d.tipo, d.dia)), pendente")
                            Button("Conferir") { idConferir = d.id; abrirConferir = true }
                                .botaoStudio(.principal)
                        }
                    }
                    ForEach(descartados) { d in
                        VStack(alignment: .leading, spacing: 8) {
                            Text("\(Self.rotulo(d.tipo, d.dia)), descartado")
                            Button("Reabrir") { Task { await reabrir(d.id) } }.botaoStudio(.secundario)
                        }
                    }
                    // Só os mais recentes ficam na lista; os demais abrem numa janela com filtro de mês e ano.
                    ForEach(confirmados.prefix(Self.recentes)) { d in
                        Text("\(Self.rotulo(d.tipo, d.dia)), confirmado")
                    }
                    if confirmados.count > Self.recentes {
                        Button("Ver todos os confirmados (\(confirmados.count))") { verConfirmados = true }.botaoStudio(.secundario)
                    }
                }
            }.grupoStudio()
            Text("O StudioLibre não substitui um profissional de saúde.").font(.footnote)
        }.temaStudio()
        .sheet(isPresented: $verConfirmados) { ConfirmadosView(documentos: confirmados) }
        .navigationDestination(isPresented: $abrirConferir) { ConferirView(soId: idConferir) }
        .task { await recarregar() }
        .refreshable { await recarregar() }
        .fullScreenCover(isPresented: $camera) {
            CameraDocumento { pdf in
                camera = false
                if let pdf = pdf {
                    let f = DateFormatter(); f.locale = Locale(identifier: "pt_BR"); f.dateFormat = "dd-MM-yyyy 'às' HH.mm"
                    Task { await adicionar([(pdf, "Digitalização de \(f.string(from: Date())).pdf")]) }
                }
            }
            .ignoresSafeArea()
        }
        .fileImporter(isPresented: $arquivo, allowedContentTypes: [.pdf, .image], allowsMultipleSelection: true) { resultado in
            guard case .success(let urls) = resultado, !urls.isEmpty else { return }
            var lidos: [(Data, String)] = []
            var naoAbriu: [String] = []
            for url in urls {
                let acesso = url.startAccessingSecurityScopedResource()
                defer { if acesso { url.stopAccessingSecurityScopedResource() } }
                if let dados = try? Data(contentsOf: url) { lidos.append((dados, url.lastPathComponent)) } else { naoAbriu.append(url.lastPathComponent) }
            }
            if lidos.isEmpty {
                let t = naoAbriu.count == 1 ? "Não consegui abrir o arquivo \(naoAbriu[0])." : "Não consegui abrir os arquivos escolhidos."
                erro = t
                anunciar(t)
                return
            }
            Task { await adicionar(lidos, naoAbriu: naoAbriu) }
        }
    }

    /// Envia um ou mais documentos, um de cada vez, e diz quais foram recebidos e quais falharam.
    private func adicionar(_ docs: [(Data, String)], naoAbriu: [String] = []) async {
        enviando = true; aviso = nil; erro = nil
        defer { enviando = false }
        var recebidos: [String] = []
        var falhas: [String] = naoAbriu
        var motivo: String?
        for (dados, nome) in docs {
            do {
                try await Painel.adicionarDocumento(dados, nome: nome)
                recebidos.append(nome)
            } catch {
                falhas.append(nome)
                motivo = (error as? LocalizedError)?.errorDescription
            }
        }
        if !recebidos.isEmpty {
            let lista = recebidos.joined(separator: "; ")
            let quando = "O StudioLibre vai ler e avisar quando houver o que conferir."
            aviso = recebidos.count == 1 ? "Recebido: \(lista). \(quando)" : "Recebidos \(recebidos.count) documentos: \(lista). \(quando)"
            anunciar(aviso ?? "")
            await recarregar()
        }
        if !falhas.isEmpty {
            let lista = falhas.joined(separator: "; ")
            let t = (falhas.count == 1 ? "Não consegui adicionar \(lista)." : "Não consegui adicionar \(falhas.count) documentos: \(lista).") + " " + (motivo ?? "Tente de novo.")
            erro = t
            anunciar(t)
        }
    }

    private func recarregar() async {
        do {
            let c = try await Painel.conferencia()
            aConferir = c.documentos
            descartados = c.descartados ?? []
            confirmados = c.confirmados ?? []
            erro = nil
        } catch {
            erro = (error as? LocalizedError)?.errorDescription ?? "Não consegui carregar os documentos. Puxe a tela para baixo para tentar de novo."
        }
    }

    /// Quantos documentos confirmados ficam na lista; o restante abre em "Ver todos os confirmados".
    static let recentes = 3

    /// "Exame de laboratório, 20/11/2026" a partir do tipo e do dia (AAAA-MM-DD) do servidor.
    static func rotulo(_ tipo: String, _ dia: String) -> String {
        let t = tipo.prefix(1).uppercased() + tipo.dropFirst()
        let p = dia.split(separator: "-")
        return p.count == 3 ? "\(t), \(p[2])/\(p[1])/\(p[0])" : t
    }

    private func reabrir(_ id: Int) async {
        do {
            try await Painel.decidir(id, acao: "reabrir")
            aviso = "Documento devolvido à conferência."
            anunciar("Documento devolvido à conferência.")
            await recarregar()
        } catch {
            erro = (error as? LocalizedError)?.errorDescription ?? "Não consegui reabrir o documento. Tente de novo."
            anunciar(erro ?? "")
        }
    }
}

/// Digitalização de documento do iOS (detecta as bordas e corrige a perspectiva); as páginas viram um PDF.
struct CameraDocumento: UIViewControllerRepresentable {
    let aoTerminar: (Data?) -> Void

    func makeUIViewController(context: Context) -> VNDocumentCameraViewController {
        let v = VNDocumentCameraViewController()
        v.delegate = context.coordinator
        return v
    }

    func updateUIViewController(_ v: VNDocumentCameraViewController, context: Context) {}
    func makeCoordinator() -> Coordinator { Coordinator(aoTerminar) }

    final class Coordinator: NSObject, VNDocumentCameraViewControllerDelegate {
        let aoTerminar: (Data?) -> Void
        init(_ f: @escaping (Data?) -> Void) { aoTerminar = f }

        func documentCameraViewController(_ c: VNDocumentCameraViewController, didFinishWith scan: VNDocumentCameraScan) {
            aoTerminar(scan.pageCount > 0 ? Coordinator.pdf(scan) : nil)
        }
        func documentCameraViewControllerDidCancel(_ c: VNDocumentCameraViewController) { aoTerminar(nil) }
        func documentCameraViewController(_ c: VNDocumentCameraViewController, didFailWithError error: Error) { aoTerminar(nil) }

        static func pdf(_ scan: VNDocumentCameraScan) -> Data {
            let primeira = scan.imageOfPage(at: 0).size
            let r = UIGraphicsPDFRenderer(bounds: CGRect(origin: .zero, size: primeira))
            return r.pdfData { ctx in
                for i in 0..<scan.pageCount {
                    let img = scan.imageOfPage(at: i)
                    let caixa = CGRect(origin: .zero, size: img.size)
                    ctx.beginPage(withBounds: caixa, pageInfo: [:])
                    img.draw(in: caixa)
                }
            }
        }
    }
}


/// Conferência: o StudioLibre leu o documento; a pessoa confere o que foi lido antes de ele entrar nos registros.
struct ConferirView: View {
    /// Quando informado, mostra só esse documento (vindo do botão Conferir da lista).
    var soId: Int? = nil
    @State private var docs: [DocumentoAConferir] = []
    @State private var carregou = false
    @State private var erro: String?
    @State private var aviso: String?
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        List {
            if let aviso = aviso { Text(aviso) }
            if let erro = erro { Text(erro).foregroundColor(Cor.erro) }
            if carregou && docs.isEmpty {
                Text("Nenhum documento aguarda conferência. Quando um documento for lido, ele aparece aqui para você conferir antes de entrar nos seus registros.")
            }
            ForEach(docs.filter { soId == nil || $0.id == soId }) { d in
                ConferirDocumento(doc: d) { texto in
                    aviso = texto
                    anunciar(texto)
                    // Vindo da lista, depois de guardar ou descartar volta para ela (o aviso é anunciado pelo leitor de tela).
                    if soId != nil { dismiss() } else { Task { await recarregar() } }
                } falha: { texto in
                    erro = texto
                    anunciar(texto)
                }
            }
            Text("O StudioLibre não substitui um profissional de saúde.").font(.footnote)
        }.temaStudio()
        .navigationTitle("Conferir")
        .navigationBarTitleDisplayMode(.inline)
        .task { await recarregar() }
        .refreshable { await recarregar() }
    }

    private func recarregar() async {
        do {
            let r = try await Painel.conferencia()
            docs = r.documentos
            erro = nil
        } catch {
            erro = (error as? LocalizedError)?.errorDescription ?? "Não consegui carregar os documentos."
        }
        carregou = true
    }
}

struct ConferirDocumento: View {
    let doc: DocumentoAConferir
    let pronto: (String) -> Void
    let falha: (String) -> Void
    @State private var sem = ""
    @State private var data = Date()
    @State private var confirmarDescarte = false
    @State private var ocupado = false

    var body: some View {
        Section(doc.tipo) {
            ForEach(Array(doc.resumo.components(separatedBy: "\n").enumerated()), id: \.offset) { _, l in Text(l) }
            if doc.dia.isEmpty {
                DatePicker("Data do documento", selection: $data, displayedComponents: .date)
            }
            TextField("Itens a deixar de fora (números separados por vírgula)", text: $sem)
                .keyboardType(.numbersAndPunctuation)
            Button("Guardar nos meus registros") { Task { await decidir("confirmar") } }.botaoStudio(.principal).disabled(ocupado)
            Button("Descartar o documento", role: .destructive) { confirmarDescarte = true }.botaoStudio(.destrutivo).disabled(ocupado)
                .confirmationDialog("Descartar este documento? Os dados lidos dele não serão guardados, mas você pode reabri-lo depois em Descartados.", isPresented: $confirmarDescarte, titleVisibility: .visible) {
                    Button("Descartar", role: .destructive) { Task { await decidir("descartar") } }
                    Button("Cancelar", role: .cancel) {}
                }
        }.grupoStudio()
    }

    private func decidir(_ acao: String) async {
        ocupado = true
        defer { ocupado = false }
        let itens = sem.split(whereSeparator: { ",; ".contains($0) }).compactMap { Int($0) }
        var dia = ""
        if doc.dia.isEmpty {
            let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd"; f.locale = Locale(identifier: "en_US_POSIX")
            dia = f.string(from: data)
        }
        do {
            try await Painel.decidir(doc.id, acao: acao, dia: dia, sem: itens)
            pronto(acao == "confirmar" ? "Documento guardado nos seus registros." : "Documento descartado.")
        } catch {
            falha((error as? LocalizedError)?.errorDescription ?? "Não consegui concluir. Tente de novo.")
        }
    }
}


/// Todos os documentos já confirmados, com filtro de mês e ano.
struct ConfirmadosView: View {
    let documentos: [DocumentoConfirmado]
    @State private var mes = 0   // 0 = todos
    @State private var ano = 0   // 0 = todos
    @Environment(\.dismiss) private var dismiss

    private static let meses = ["janeiro", "fevereiro", "março", "abril", "maio", "junho", "julho", "agosto", "setembro", "outubro", "novembro", "dezembro"]

    private func partes(_ dia: String) -> (ano: Int, mes: Int)? {
        let p = dia.split(separator: "-")
        guard p.count == 3, let a = Int(p[0]), let m = Int(p[1]) else { return nil }
        return (a, m)
    }

    private var anos: [Int] { Array(Set(documentos.compactMap { partes($0.dia)?.ano })).sorted(by: >) }

    private var filtrados: [DocumentoConfirmado] {
        documentos.filter { d in
            if mes == 0 && ano == 0 { return true }
            guard let p = partes(d.dia) else { return false }
            return (mes == 0 || p.mes == mes) && (ano == 0 || p.ano == ano)
        }
    }

    var body: some View {
        NavigationStack {
            List {
                Section("Filtro") {
                    Picker("Mês", selection: $mes) {
                        Text("Todos").tag(0)
                        ForEach(1...12, id: \.self) { Text(Self.meses[$0 - 1].capitalized).tag($0) }
                    }.pickerStyle(.menu)
                    Picker("Ano", selection: $ano) {
                        Text("Todos").tag(0)
                        ForEach(anos, id: \.self) { Text(String($0)).tag($0) }
                    }.pickerStyle(.menu)
                }.grupoStudio()
                Section("\(filtrados.count) documento(s)") {
                    if filtrados.isEmpty {
                        Text("Nenhum documento confirmado neste período. Escolha outro mês ou ano.")
                    } else {
                        ForEach(filtrados) { d in Text(DocumentosView.rotulo(d.tipo, d.dia)) }
                    }
                }.grupoStudio()
            }.temaStudio()
            .navigationTitle("Documentos confirmados")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Fechar") { dismiss() } } }
        }
    }
}
