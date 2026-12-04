import SwiftUI

/// Tema do StudioLibre no app: fundo, grupos, bordas e botões na mesma família de cores da web (veja Cores.swift).
/// Texto, rótulos e ordem de leitura não mudam: só a aparência.
struct TemaDeLista: ViewModifier {
    func body(content: Content) -> some View {
        content
            .scrollContentBackground(.hidden)
            .background(Cor.fundo)
    }
}

/// Cada linha de um grupo leva fundo de superfície e borda fina, como as caixas e as tabelas da web.
struct GrupoDeLista: ViewModifier {
    func body(content: Content) -> some View {
        content
            .listRowBackground(Rectangle().fill(Cor.superficie).overlay(Rectangle().stroke(Cor.linha, lineWidth: 1)))
            .listRowSeparatorTint(Cor.linha)
    }
}

enum TipoDeBotao { case principal, secundario, destrutivo }

/// Botão com cor e borda: principal (preenchido), secundário (contorno) e destrutivo (contorno na cor de erro).
struct BotaoStudio: ButtonStyle {
    var tipo: TipoDeBotao = .secundario

    func makeBody(configuration: Configuration) -> some View {
        VistaDoBotao(configuracao: configuration, tipo: tipo)
    }
}

private struct VistaDoBotao: View {
    let configuracao: ButtonStyleConfiguration
    let tipo: TipoDeBotao
    @Environment(\.isEnabled) private var habilitado

    private var cor: Color { tipo == .destrutivo ? Cor.erro : Cor.acento }

    var body: some View {
        configuracao.label
            .font(.body.weight(.semibold))
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity, minHeight: 44)
            .foregroundColor(tipo == .principal ? Cor.sobreAcento : cor)
            .background(RoundedRectangle(cornerRadius: 8).fill(tipo == .principal ? cor : cor.opacity(configuracao.isPressed ? 0.22 : 0.10)))
            .overlay(RoundedRectangle(cornerRadius: 8).stroke(cor, lineWidth: 2))
            .opacity(habilitado ? (configuracao.isPressed && tipo == .principal ? 0.85 : 1) : 0.5)
    }
}

extension View {
    /// Fundo da tela de lista ou formulário, na cor da família.
    func temaStudio() -> some View { modifier(TemaDeLista()) }
    /// Linhas de um grupo (Section) com superfície e borda.
    func grupoStudio() -> some View { modifier(GrupoDeLista()) }
    func botaoStudio(_ tipo: TipoDeBotao = .secundario) -> some View { buttonStyle(BotaoStudio(tipo: tipo)) }
}
