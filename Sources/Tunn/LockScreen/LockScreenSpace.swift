import AppKit

/// Puts windows above the lock screen, which no ordinary window level can reach.
///
/// macOS has no public way to do this. The functions are looked up while the app runs, so if a macOS update removes
/// them the lyrics simply do not show there and nothing else breaks. The lock itself is never touched: the password
/// field stays in charge, and these windows never receive the keyboard.
@MainActor
enum LockScreenSpace {
    /// The lock screen is at 300. Notification Center uses 400 to show above it.
    private static let aboveLockScreen: Int32 = 400
    private static let moveFromEverySpace: Int32 = 7

    private struct Functions {
        typealias Connection = @convention(c) () -> Int32
        typealias Create = @convention(c) (Int32, Int32, UnsafeRawPointer?) -> UInt64
        typealias SetLevel = @convention(c) (Int32, UInt64, Int32) -> Int32
        typealias Show = @convention(c) (Int32, CFArray) -> Int32
        typealias Move = @convention(c) (Int32, UInt64, CFArray, Int32) -> Int32

        let connection: Connection, create: Create, setLevel: SetLevel, show: Show, move: Move

        init?() {
            guard let library = dlopen("/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight", RTLD_NOW),
                  let connection = dlsym(library, "SLSMainConnectionID"), let create = dlsym(library, "SLSSpaceCreate"),
                  let setLevel = dlsym(library, "SLSSpaceSetAbsoluteLevel"), let show = dlsym(library, "SLSShowSpaces"),
                  let move = dlsym(library, "SLSSpaceAddWindowsAndRemoveFromSpaces") else { return nil }
            self.connection = unsafeBitCast(connection, to: Connection.self)
            self.create = unsafeBitCast(create, to: Create.self)
            self.setLevel = unsafeBitCast(setLevel, to: SetLevel.self)
            self.show = unsafeBitCast(show, to: Show.self)
            self.move = unsafeBitCast(move, to: Move.self)
        }
    }

    private static let functions = Functions()
    private static let space: UInt64? = {
        guard let functions else { return nil }
        let connection = functions.connection(), space = functions.create(connection, 1, nil)
        guard space != 0 else { return nil }
        _ = functions.setLevel(connection, space, aboveLockScreen)
        _ = functions.show(connection, [NSNumber(value: space)] as CFArray)
        return space
    }()

    static var isAvailable: Bool { space != nil }

    /// The window must already be on screen.
    static func raise(_ window: NSWindow) {
        guard let functions, let space, window.windowNumber > 0 else { return }
        _ = functions.move(functions.connection(), space, [NSNumber(value: window.windowNumber)] as CFArray, moveFromEverySpace)
    }

    /// What macOS itself says about this user's session. Another user's session counts as not locked.
    static var isMacLocked: Bool {
        guard let session = CGSessionCopyCurrentDictionary() as? [String: Any] else { return false }
        return session["CGSSessionScreenIsLocked"] as? Bool ?? false
    }

    /// Locks the Mac the way Control-Command-Q does. Returns false if this macOS does not offer it.
    static func lockMac() -> Bool {
        typealias Lock = @convention(c) () -> Int32
        guard let library = dlopen("/System/Library/PrivateFrameworks/login.framework/login", RTLD_NOW),
              let symbol = dlsym(library, "SACLockScreenImmediate") else { return false }
        return unsafeBitCast(symbol, to: Lock.self)() == 0
    }
}
