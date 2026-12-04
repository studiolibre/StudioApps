import SwiftUI

@main
struct StudioApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @StateObject private var estado = Estado.compartilhado

    var body: some Scene {
        WindowGroup {
            RaizView().environmentObject(estado).tint(Cor.acento)
        }
    }
}

final class AppDelegate: NSObject, UIApplicationDelegate {
    // Os observadores do app Saúde precisam existir já na abertura, inclusive quando o iOS
    // acorda o app em segundo plano para entregar dados novos.
    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        if Estado.compartilhado.envioAutomatico {
            Saude.compartilhado.iniciarObservadores()
        }
        if Estado.compartilhado.notificacoes {
            Task { await Avisos.renovarRegistro() }
        }
        return true
    }

    func application(_ application: UIApplication, didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data) {
        let hex = deviceToken.map { String(format: "%02x", $0) }.joined()
        Avisos.tokenAparelho = hex
        guard Estado.compartilhado.notificacoes else { return }
        Task { try? await Painel.registrarAparelho(hex) }
    }
}
