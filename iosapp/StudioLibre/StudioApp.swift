import SwiftUI
import UserNotifications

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

final class AppDelegate: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate {
    // Os observadores do app Saúde precisam existir já na abertura, inclusive quando o iOS
    // acorda o app em segundo plano para entregar dados novos.
    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        UNUserNotificationCenter.current().delegate = self
        if Estado.compartilhado.envioAutomatico {
            Saude.compartilhado.iniciarObservadores()
        }
        if Estado.compartilhado.notificacoes {
            Task { await Avisos.renovarRegistro() }
        }
        return true
    }

    /// Com o app aberto, a notificação também aparece como faixa.
    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler([.banner, .list, .sound])
    }

    /// O toque na notificação leva direto à tela da informação (o servidor manda `destino`; o app abre a aba e a subaba certas).
    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
                                withCompletionHandler completionHandler: @escaping () -> Void) {
        if let d = response.notification.request.content.userInfo["destino"] as? String {
            Task { @MainActor in Estado.compartilhado.destino = d }
        }
        completionHandler()
    }

    func application(_ application: UIApplication, didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data) {
        let hex = deviceToken.map { String(format: "%02x", $0) }.joined()
        Avisos.tokenAparelho = hex
        guard Estado.compartilhado.notificacoes else { return }
        Task { try? await Painel.registrarAparelho(hex) }
    }
}
