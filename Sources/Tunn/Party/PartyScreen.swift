import AppKit

/// What Party Mode needs to know about a connected screen.
struct PartyScreen: Equatable, Identifiable {
    let id: UInt32
    let name: String
    let isBuiltIn: Bool
    /// The screen with the menu bar.
    let isPrimary: Bool

    var isLikelyTV: Bool { !isPrimary && !isBuiltIn }

    @MainActor static var connected: [PartyScreen] {
        NSScreen.screens.enumerated().map { index, screen in
            let id = OverlayWindowManager.displayID(for: screen)
            return PartyScreen(id: id, name: screen.localizedName, isBuiltIn: CGDisplayIsBuiltin(id) != 0, isPrimary: index == 0)
        }
    }

    /// The screen for the party. A TV chosen by name is waited for (nil) while it is off or unplugged.
    /// With no choice, a second screen wins, because that is usually the TV.
    static func pick(named choice: String, from screens: [PartyScreen], current: UInt32?) -> PartyScreen? {
        guard choice.isEmpty else { return screens.first { $0.name == choice } }
        return screens.first(where: \.isLikelyTV)
            ?? screens.first { $0.id == current }
            ?? screens.first
    }
}
