import SwiftUI

/// Swipe right: next song. Swipe left: previous song. The record, its sleeve
/// and the caption slide off with the finger and the next record is put on.
enum SwipeDirection {
    case next, previous
}

extension Notification.Name {
    /// Posted by the record when a quick sideways swipe starts on it
    /// (userInfo["forward"]: Bool), because the record handles its own touches.
    static let vinylSwipe = Notification.Name("vinyl.swipe")
    /// A quick upward flick that started on the record: bring up the crate.
    static let vinylOpenCrate = Notification.Name("vinyl.openCrate")
}

/// How far the foreground of the scene is displaced by a swipe, and the screen width.
struct SceneSwipe: Equatable {
    var offset: CGFloat = 0
    var width: CGFloat = 1
    /// The needle is up on its rest (record change in progress); the platter slows.
    var armUp = false

    var progress: CGFloat { min(1, abs(offset) / max(width, 1)) }
}

private struct SceneSwipeKey: EnvironmentKey {
    static let defaultValue = SceneSwipe()
}

extension EnvironmentValues {
    var sceneSwipe: SceneSwipe {
        get { self[SceneSwipeKey.self] }
        set { self[SceneSwipeKey.self] = newValue }
    }
}

extension View {
    /// Slides, shrinks and tilts slightly with the swipe.
    func swipeEffect(_ swipe: SceneSwipe) -> some View {
        self
            .offset(x: swipe.offset)
            .scaleEffect(1 - swipe.progress * 0.07)
            .rotationEffect(.degrees(Double(swipe.offset / max(swipe.width, 1)) * 6))
    }
}
