import AVFoundation

// A live mouse is the default when the hardware, permissions and profile
// agree. There is no separate "start" flag to become stale.
enum Surface: Equatable { case prompt, settings, guide, lessons, hud }

enum DesktopSetup: Equatable {
    case requestCamera, cameraSettings, restricted, waitingForCamera
    case resume, retry(String), accessibility, warmingUp, unlock, calibrating, calibrate, active

    static func next(camera:AVAuthorizationStatus, asking:Bool, accessibility:Bool,
                     ready:Bool, paused:Bool, locked:Bool, problem:String?, calibrating:Bool,
                     calibrated:Bool) -> Self {
        if calibrating { return .calibrating }
        if paused { return .resume }
        if asking { return .waitingForCamera }
        switch camera {
        case .notDetermined: return .requestCamera
        case .restricted: return .restricted
        case .denied: return .cameraSettings
        case .authorized: break
        @unknown default: return .cameraSettings
        }
        if let problem { return .retry(problem) }
        if !accessibility { return .accessibility }
        if !ready { return .warmingUp }
        if !calibrated { return .calibrate }
        if locked { return .unlock }
        return .active
    }

    func surface(settings:Bool, learning:Bool = false) -> Surface {
        if self == .calibrating { return .guide }
        if settings { return .settings }
        if learning && (self == .active || self == .calibrate || self == .unlock) { return .lessons }
        // The HUD also handles unlocking by gesture.
        return self == .active || self == .unlock ? .hud : .prompt
    }

    func allowsInput(settings:Bool, sleeping:Bool) -> Bool {
        self == .active && !settings && !sleeping
    }

    var button: String? {
        switch self {
        case .requestCamera: return "Allow camera"
        case .cameraSettings: return "Open Camera settings"
        case .accessibility: return "Allow mouse control"
        case .resume: return "Resume"
        case .retry: return "Try again"
        case .calibrate: return "Calibrate"
        case .restricted, .waitingForCamera, .warmingUp, .calibrating, .active, .unlock: return nil
        }
    }

    var detail: String {
        switch self {
        case .requestCamera: return "Your camera tracks your hand locally."
        case .cameraSettings: return "Enable Fingermouse (HandScroll) in Camera."
        case .accessibility: return "Enable Fingermouse (HandScroll) in Accessibility."
        case .restricted: return "Camera access is restricted on this Mac."
        case .waitingForCamera: return "Choose Allow in the camera prompt."
        case .resume: return "Camera paused"
        case .retry(let error): return error
        case .warmingUp: return "Starting camera…"
        case .unlock: return "Locked"
        case .calibrate: return "Choose your mouse hand."
        case .calibrating: return "Calibrating"
        case .active: return "Mouse on"
        }
    }

    // Reject clicks on a button left over from a previous permission state.
    func accepts(_ displayed:Self) -> Bool { button != nil && self == displayed }
}
