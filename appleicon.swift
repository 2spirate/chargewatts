import Foundation

/// Icône batterie d'origine dans la barre des menus. Réglage non documenté du Centre de
/// contrôle (8 = masquée, absent = affichée), appliqué immédiatement et propre à ce Mac.
enum AppleIcon {
    private static let domain = "com.apple.controlcenter" as CFString
    private static let key = "Battery" as CFString

    static var hidden: Bool {
        get {
            CFPreferencesSynchronize(domain, kCFPreferencesCurrentUser, kCFPreferencesCurrentHost)
            return CFPreferencesCopyValue(key, domain, kCFPreferencesCurrentUser, kCFPreferencesCurrentHost) as? Int == 8
        }
        set {
            CFPreferencesSetValue(key, newValue ? 8 as CFNumber : nil, domain, kCFPreferencesCurrentUser, kCFPreferencesCurrentHost)
            CFPreferencesSynchronize(domain, kCFPreferencesCurrentUser, kCFPreferencesCurrentHost)
        }
    }
}
