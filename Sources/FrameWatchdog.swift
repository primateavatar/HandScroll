// AppKit can block the main queue during a menu or modal alert, including
// both the frame callback and its timer. Give delivery a fresh deadline
// after the run loop resumes. Never credit the gap to a hand gesture.
struct FrameWatchdog {
    enum Action { case wait, suspend, resume, timeout }
    private var lastPoll:Double?
    private var wasModal=false

    mutating func poll(at now:Double,lastFrame:Double,ready:Bool,modal:Bool) -> Action {
        defer { lastPoll=now; wasModal=modal }
        if modal { return .suspend }
        let delayed = lastPoll.map { now-$0 > 2 && now-lastFrame > 2 } ?? false
        if wasModal || delayed { return .resume }
        return now-lastFrame > (ready ? 4.5 : 12.0) ? .timeout : .wait
    }
}
