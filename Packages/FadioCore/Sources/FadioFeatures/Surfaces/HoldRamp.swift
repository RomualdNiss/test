import Foundation

/// Un appui long sur − ou + : la valeur avance toute seule, de plus en plus vite.
public enum HoldRamp {
    /// Le temps d'appui avant de démarrer : en dessous, c'est un simple appui.
    public static let startDelay = 0.4

    /// L'attente après le cran numéro `tick` (0 pour le premier), en secondes.
    public static func delay(after tick: Int) -> Double {
        max(0.22 - Double(tick) * 0.02, 0.08)
    }

    /// Le nombre de pas d'un cran : 1, puis 2, puis 5 si l'on garde le doigt, sans dépasser `limit`.
    public static func multiplier(at tick: Int, limit: Int) -> Int {
        let wanted = tick < 8 ? 1 : (tick < 18 ? 2 : 5)
        return max(min(wanted, limit), 1)
    }
}
