import CoreGraphics
import Foundation

/// Time since the last keyboard or mouse event in this login session.
///
/// `CGEventSource` answers this without any permission. It counts every input
/// event type when asked for the "any" type, which is every bit set.
enum UserIdle {
    static var seconds: TimeInterval {
        guard let anyInput = CGEventType(rawValue: ~0) else { return 0 }
        return CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: anyInput)
    }
}
