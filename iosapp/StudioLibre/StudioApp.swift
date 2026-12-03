import SwiftUI

@main
struct StudioApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @StateObject private var estado = Estado.compartilhado

    init() {
        // Nomes longos no seletor de subabas (como "Recuperação") encolhem um pouco em vez de ficar cortados com reticências.
        UILabel.appearance(whenContainedInInstancesOf: [UISegmentedControl.self]).adjustsFontSizeToFitWidth = true
        UILabel.appearance(whenContainedInInstancesOf: [UISegmentedControl.self]).minimumScaleFactor = 0.5
    }

    var body: some Scene {
        WindowGroup {
            RaizView().environmentObject(estado)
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
        return true
    }
}
