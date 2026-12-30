import Foundation
import Darwin

// The camera still delivers its normal stream. Skip costly pose detection
// between probes only after a sustained absence. No changes during a gesture.
struct TrackingCadence {
    private var lastCheck = -Double.infinity
    private var emptySince: Double?

    mutating func shouldProcess(at now: Double, preview: Bool) -> Bool {
        let idle = !preview && emptySince.map { now - $0 >= 1.25 } == true
        guard now - lastCheck >= (idle ? 0.078 : 1.0/70.0) else { return false }
        lastCheck = now
        return true
    }
    mutating func detected(_ present: Bool, at now: Double) {
        if present { emptySince = nil }
        else if emptySince == nil { emptySince = now }
    }
}

// A rolling process-only reading. No images, coordinates, files or network.
struct TrackingPower {
    struct Reading {
        let time: Double
        let cpu: Double
        let nanojoules: UInt64
        let frames: Int

        static func current(frames: Int) -> Reading? {
            var r = rusage_info_v6()
            let rc = withUnsafeMutablePointer(to:&r) { ptr in
                ptr.withMemoryRebound(to:rusage_info_t?.self,capacity:1) {
                    proc_pid_rusage(getpid(),RUSAGE_INFO_V6,$0)
                }
            }
            guard rc == 0 else { return nil }
            return Reading(time:ProcessInfo.processInfo.systemUptime,
                cpu:(Double(r.ri_user_time)+Double(r.ri_system_time))*secondsPerTick,
                nanojoules:r.ri_energy_nj,frames:frames)
        }
        private static let secondsPerTick:Double = {
            var base = mach_timebase_info_data_t()
            mach_timebase_info(&base)
            return Double(base.numer)/Double(base.denom)/1e9
        }()
    }
    struct Average {
        let seconds:Double
        let cpuPercent:Double
        let watts:Double?
        let rate:Double
    }
    private var history:[Reading] = []
    private var frames = 0
    mutating func processed() { frames += 1 }
    mutating func sample() {
        if let reading = Reading.current(frames:frames) { record(reading) }
    }
    mutating func record(_ r: Reading) {
        if let last = history.last {
            let gap = r.time - last.time
            if gap < 0 || gap > 3 || r.cpu < last.cpu || r.frames < last.frames { history.removeAll() }
            else if gap < 0.5 { return }
        }
        history.removeAll { r.time - $0.time > 30 }
        history.append(r)
    }
    var average: Average? {
        guard let a=history.first, let b=history.last, b.time-a.time >= 5 else { return nil }
        let dt = b.time-a.time
        let watts = b.nanojoules > a.nanojoules ? Double(b.nanojoules-a.nanojoules)/1e9/dt : nil
        return Average(seconds:dt,cpuPercent:(b.cpu-a.cpu)*100/dt,watts:watts,rate:Double(b.frames-a.frames)/dt)
    }
    var summary:String {
        guard let a=average else { return "Gathering a local reading. Check again in a few seconds." }
        let power = a.watts.map { String(format:"%.2f W", $0) } ?? "Unavailable"
        return String(format:"Last %.0f seconds\nEstimated app power    %@\nCPU    %.1f%% of one core\nHand tracking    %.0f checks/sec",
                      a.seconds,power,a.cpuPercent,a.rate)
            + "\n\nBased on macOS process counters. Camera hardware and other system services can use additional power. These readings stay on this Mac."
    }
}
