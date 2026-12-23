import AppKit

enum PlayerCommand: CaseIterable {
    case playPause, next, previous, forward, back, louder, quieter, fullScreen, party, nextStage, nextLyricStyle

    var keys: String {
        switch self {
        case .playPause: return "Space"
        case .next: return "→"
        case .previous: return "←"
        case .forward: return "⇧→"
        case .back: return "⇧←"
        case .louder: return "↑"
        case .quieter: return "↓"
        case .fullScreen: return "F"
        case .party: return "P"
        case .nextStage: return "S"
        case .nextLyricStyle: return "L"
        }
    }

    var title: String {
        switch self {
        case .playPause: return "Play or pause"
        case .next: return "Next song"
        case .previous: return "Previous song"
        case .forward: return "Forward 10 seconds"
        case .back: return "Back 10 seconds"
        case .louder: return "Louder"
        case .quieter: return "Quieter"
        case .fullScreen: return "Full screen"
        case .party: return "Party Mode"
        case .nextStage: return "Next scene or stage"
        case .nextLyricStyle: return "Next lyric style"
        }
    }

    /// Holding the key down repeats these.
    var repeats: Bool { [.forward, .back, .louder, .quieter].contains(self) }

    init?(keyCode: UInt16, characters: String?, modifiers: NSEvent.ModifierFlags) {
        let held = modifiers.intersection([.command, .control, .option, .shift])
        switch (keyCode, held) {
        case (49, []): self = .playPause
        case (124, []), (124, .command): self = .next
        case (123, []), (123, .command): self = .previous
        case (124, .shift): self = .forward
        case (123, .shift): self = .back
        case (126, []): self = .louder
        case (125, []): self = .quieter
        default:
            guard held.isEmpty else { return nil }
            switch characters?.lowercased() {
            case "f": self = .fullScreen
            case "p": self = .party
            case "s": self = .nextStage
            case "l": self = .nextLyricStyle
            default: return nil
            }
        }
    }
}

/// Listens for playback keys while one of the app's windows is in front. Typing in a text field is left alone.
@MainActor
final class PlayerKeys {
    private var monitor: Any?

    func start(isEnabled: @escaping @MainActor () -> Bool, perform: @escaping @MainActor (PlayerCommand) -> Void) {
        stop()
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            let isHandled = MainActor.assumeIsolated {
                guard isEnabled(), Self.accepts(event),
                      let command = PlayerCommand(keyCode: event.keyCode, characters: event.charactersIgnoringModifiers, modifiers: event.modifierFlags)
                else { return false }
                if !event.isARepeat || command.repeats { perform(command) }
                return true
            }
            return isHandled ? nil : event
        }
    }

    func stop() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
    }

    private static func accepts(_ event: NSEvent) -> Bool {
        guard NSApp.modalWindow == nil, let window = event.window ?? NSApp.keyWindow, window.attachedSheet == nil else { return false }
        if window.firstResponder is NSText { return false }
        // Someone who moves between controls with the keyboard needs Space and the arrows for the control in focus.
        return !NSApp.isFullKeyboardAccessEnabled || window.firstResponder === window
    }
}

extension CaseIterable where Self: Equatable {
    /// The case after this one, going back to the first at the end.
    var following: Self {
        let all = Array(Self.allCases)
        guard let index = all.firstIndex(of: self) else { return self }
        return all[(index + 1) % all.count]
    }
}
