import Foundation
import UserNotifications

/// Avisos locais do próprio app (sem servidor): falha de coleta e coleta parada há mais de 24 horas.
enum Avisos {
    private static var centro: UNUserNotificationCenter { UNUserNotificationCenter.current() }

    static func pedirPermissao() async -> Bool {
        (try? await centro.requestAuthorization(options: [.alert, .sound])) ?? false
    }

    /// Reprograma o aviso de "coleta parada": cada coleta bem-sucedida empurra o aviso para 24 horas depois.
    static func agendarParado() async {
        centro.removePendingNotificationRequests(withIdentifiers: ["parado"])
        let conteudo = UNMutableNotificationContent()
        conteudo.title = "Envio de saúde parado"
        conteudo.body = "Nenhum dado de saúde foi coletado nas últimas 24 horas. Abra o StudioLibre para conferir."
        conteudo.sound = .default
        let gatilho = UNTimeIntervalNotificationTrigger(timeInterval: 24 * 3600, repeats: false)
        try? await centro.add(UNNotificationRequest(identifier: "parado", content: conteudo, trigger: gatilho))
    }

    /// Falha na coleta em segundo plano: no máximo um aviso a cada 6 horas.
    static func falhou() async {
        let chave = "ultimoAvisoFalha"
        if let ultimo = UserDefaults.standard.object(forKey: chave) as? Date, Date().timeIntervalSince(ultimo) < 6 * 3600 { return }
        UserDefaults.standard.set(Date(), forKey: chave)
        let conteudo = UNMutableNotificationContent()
        conteudo.title = "Falha na coleta de saúde"
        conteudo.body = "A coleta automática não funcionou. Abra o StudioLibre para ver o motivo."
        conteudo.sound = .default
        try? await centro.add(UNNotificationRequest(identifier: "falha", content: conteudo, trigger: nil))
    }

    static func cancelarTodos() {
        centro.removePendingNotificationRequests(withIdentifiers: ["parado", "falha"])
    }
}
