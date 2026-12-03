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
            if i < secoes.count {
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
    @State private var recebidos: [String] = []

    var body: some View {
        List {
            Section("Adicionar documento") {
                if VNDocumentCameraViewController.isSupported {
                    Button("Digitalizar com a câmera") { camera = true }.disabled(enviando)
                }
                Button("Escolher um arquivo") { arquivo = true }.disabled(enviando)
                if enviando { Text("Adicionando, aguarde.") }
                if let aviso = aviso { Text(aviso) }
                if let erro = erro { Text(erro).foregroundColor(.red) }
            }
            Section("Recebidos") {
                if recebidos.isEmpty {
                    Text("Nenhum documento recebido ainda. Adicione um exame, uma receita ou um encaminhamento; o StudioLibre lê o documento e avisa quando houver o que conferir.")
                } else {
                    ForEach(Array(recebidos.enumerated()), id: \.offset) { _, linha in Text(linha) }
                }
            }
            Text("O StudioLibre não substitui um profissional de saúde.").font(.footnote)
        }
        .task { await recarregar() }
        .refreshable { await recarregar() }
        .fullScreenCover(isPresented: $camera) {
            CameraDocumento { pdf in
                camera = false
                if let pdf = pdf { Task { await adicionar(pdf, nome: "Digitalização \(Date().formatted(date: .numeric, time: .omitted)).pdf") } }
            }
            .ignoresSafeArea()
        }
        .fileImporter(isPresented: $arquivo, allowedContentTypes: [.pdf, .image], allowsMultipleSelection: false) { resultado in
            guard case .success(let urls) = resultado, let url = urls.first else { return }
            let acesso = url.startAccessingSecurityScopedResource()
            defer { if acesso { url.stopAccessingSecurityScopedResource() } }
            guard let dados = try? Data(contentsOf: url) else {
                erro = "Não consegui abrir o arquivo escolhido."
                anunciar("Não consegui abrir o arquivo escolhido.")
                return
            }
            Task { await adicionar(dados, nome: url.lastPathComponent) }
        }
    }

    private func adicionar(_ dados: Data, nome: String) async {
        enviando = true; aviso = nil; erro = nil
        defer { enviando = false }
        do {
            try await Painel.adicionarDocumento(dados, nome: nome)
            aviso = "Documento adicionado. O StudioLibre vai ler e avisar quando houver o que conferir."
            anunciar(aviso ?? "")
            await recarregar()
        } catch {
            let t = (error as? LocalizedError)?.errorDescription ?? "Não consegui adicionar o documento. Tente de novo."
            erro = t
            anunciar(t)
        }
    }

    private func recarregar() async {
        if let r = try? await Painel.buscar("documentos") {
            recebidos = r.texto.components(separatedBy: "\n").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty && !$0.hasPrefix("Ainda não há dados") }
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
