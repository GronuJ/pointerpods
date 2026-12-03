import AppKit
import MediaPlayer

/// Moves the PowerPoint slideshow forward or back through AppleScript.
/// macOS asks once for permission to control PowerPoint (Privacy & Security › Automation).
@MainActor
final class PowerPointSlides {
    enum Direction {
        case next, previous

        var command: String {
            switch self {
            case .next: "go to next slide"
            case .previous: "go to previous slide"
            }
        }
    }

    /// Whether PowerPoint has a slideshow open, or nil if it can't be asked (not running, or not allowed).
    func isSlideshowOpen() -> Bool? {
        guard !NSRunningApplication.runningApplications(withBundleIdentifier: Displays.powerPointBundleID).isEmpty
        else { return false }
        var error: NSDictionary?
        let result = NSAppleScript(source: """
        tell application id "\(Displays.powerPointBundleID)" to return (count of slide show windows) > 0
        """)?.executeAndReturnError(&error)
        guard error == nil, let result else { return nil }
        return result.booleanValue
    }

    /// Returns an error message, or nil if it worked (or there was no slideshow to move).
    func go(_ direction: Direction) -> String? {
        // `tell application` would launch PowerPoint, so only talk to it when it's running.
        guard !NSRunningApplication.runningApplications(withBundleIdentifier: Displays.powerPointBundleID).isEmpty
        else { return nil }
        let source = """
        tell application id "\(Displays.powerPointBundleID)"
            if (count of slide show windows) > 0 then
                \(direction.command) (slide show view of slide show window 1)
            end if
        end tell
        """
        var error: NSDictionary?
        NSAppleScript(source: source)?.executeAndReturnError(&error)
        guard let error else { return nil }
        let code = error[NSAppleScript.errorNumber] as? Int ?? 0
        if code == -1743 {
            return "Allow PointerPods to control PowerPoint: System Settings › Privacy & Security › Automation"
        }
        return "Could not change the slide (\(error[NSAppleScript.errorMessage] as? String ?? "error \(code)"))"
    }
}

/// Receives AirPods stem presses. macOS sends them as media commands to the "now playing" app,
/// so PointerPods claims that role only while a slideshow runs, and gives it back afterwards so
/// a press plays and pauses music again.
///
/// AirPods send: 1 press → play/pause, 2 presses → next track, 3 presses → previous track.
/// PointerPods maps 1 press → next slide, 2 or 3 presses → previous slide: easy to remember,
/// and a triple press is hard to hit reliably.
@MainActor
final class StemPressListener {
    var onNext: (() -> Void)?
    var onPrevious: (() -> Void)?
    private(set) var isActive = false

    private var targets: [(MPRemoteCommand, Any)] = []
    /// Commands before then are dropped.
    private var ignoreUntil = Date.distantPast

    /// One press can arrive as a burst of commands (seen: 4 × pause within 0.1 s), so after a
    /// press the next 0.4 s are ignored. Two presses come as one "next track" command anyway.
    static let burstWindow: TimeInterval = 0.4

    /// Drops commands for a while, e.g. around an audio route change, when macOS pauses by itself.
    func ignore(for seconds: TimeInterval) {
        ignoreUntil = max(ignoreUntil, Date().addingTimeInterval(seconds))
    }

    func setActive(_ active: Bool) {
        guard active != isActive else { return }
        isActive = active
        Log.write(active ? "slideshow found: listening for AirPods presses" : "no slideshow: AirPods presses go back to music")
        active ? claim() : release()
    }

    private func claim() {
        let center = MPRemoteCommandCenter.shared()
        let mapping: [(String, MPRemoteCommand, Bool)] = [
            ("togglePlayPause", center.togglePlayPauseCommand, true),
            ("play", center.playCommand, true),
            ("pause", center.pauseCommand, true),
            ("nextTrack", center.nextTrackCommand, false),
            ("previousTrack", center.previousTrackCommand, false),
        ]
        for (name, command, forward) in mapping {
            command.isEnabled = true
            targets.append((command, command.addTarget { [weak self] _ in
                MainActor.assumeIsolated {
                    guard let self else { return }
                    let now = Date()
                    guard now >= self.ignoreUntil else {
                        Log.write("stem press \(name) ignored (burst or audio route change)")
                        return
                    }
                    self.ignoreUntil = now.addingTimeInterval(Self.burstWindow)
                    Log.write("stem press \(name) -> \(forward ? "next" : "previous") slide")
                    forward ? self.onNext?() : self.onPrevious?()
                }
                return .success
            }))
        }

        let info = MPNowPlayingInfoCenter.default()
        info.nowPlayingInfo = [MPMediaItemPropertyTitle: "PointerPods slideshow remote",
                               MPNowPlayingInfoPropertyPlaybackRate: 1.0]
        info.playbackState = .playing
    }

    private func release() {
        for (command, target) in targets {
            command.removeTarget(target)
            command.isEnabled = false
        }
        targets.removeAll()
        let info = MPNowPlayingInfoCenter.default()
        info.playbackState = .stopped
        info.nowPlayingInfo = nil
    }
}
