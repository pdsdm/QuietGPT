import Foundation

nonisolated enum ToolGuard {
    private static let claim = try? NSRegularExpression(
        pattern: #"\b(i ?(have|ve)|i've)( now| just| already)? (set|added|created|scheduled|booked|sent|deleted|cancell?ed|removed|moved|texted|messaged|called|reminded|saved|put)\b|\b(he|ya he|lo he|la he|te he) (puesto|anadido|creado|programado|reservado|enviado|borrado|eliminado|cancelado|movido|llamado|guardado|apuntado)\b|\b(he|ja he) (posat|afegit|creat|programat|reservat|enviat|esborrat|eliminat|cancel la?t|mogut|trucat|desat|apuntat)\b|\b(reminder|alarm|timer|event|appointment|meeting) (is |has been |was )?(now )?(set|created|added|scheduled|booked|cancell?ed|deleted|moved)\b|\b(message|text|email) (is |has been |was )(sent|delivered)\b|\b(recordatorio|alarma|evento|cita|mensaje) (esta |ha sido |fue )?(puesto|puesta|creado|creada|programado|programada|enviado|cancelado|cancelada|borrado|borrada)\b"#,
        options: [.caseInsensitive]
    )

    static var honest: String {
        String(localized: "I did not do that, so nothing changed. QuietGPT changes your calendar, reminders and alarms only after you tap Allow, and it can't send messages or make calls yet.")
    }

    static func claimsAction(_ text: String) -> Bool {
        let folded = text.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil).replacingOccurrences(of: "’", with: "'").replacingOccurrences(of: "·", with: " ")
        return claim?.firstMatch(in: folded, range: NSRange(folded.startIndex..., in: folded)) != nil
    }

    static func checked(_ reply: String, acted: Bool) -> String {
        acted || !claimsAction(reply) ? reply : honest
    }
}
