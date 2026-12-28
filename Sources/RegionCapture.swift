import AppKit
import ScreenCaptureKit
import ImageIO
import UniformTypeIdentifiers

enum RegionCapture {
    enum Failure:Error { case permission, display, encoding, storage }
    // Re-read the macOS Screenshot destination for every save. Users can
    // change it via Shift-Command-5 while Fingermouse is running.
    static var folder:URL {
        let value = CFPreferencesCopyAppValue("location" as CFString, "com.apple.screencapture" as CFString) as? String
        return destination(value)
    }
    static func destination(_ value:String?) -> URL {
        if let value, !value.isEmpty {
            if value.hasPrefix("file:"), let url = URL(string:value), url.isFileURL,
               url.host == nil || url.host == "" || url.host == "localhost", url.path.hasPrefix("/") {
                return url.standardizedFileURL
            }
            if value.hasPrefix("/") || value.hasPrefix("~/") {
                return URL(fileURLWithPath:(value as NSString).expandingTildeInPath,isDirectory:true).standardizedFileURL
            }
        }
        return FileManager.default.urls(for:.desktopDirectory,in:.userDomainMask)[0]
    }
    static func label(_ directory:URL) -> String {
        (directory.path as NSString).abbreviatingWithTildeInPath
    }
    static func prepareFolder(_ url:URL) throws {
        try FileManager.default.createDirectory(at:url,withIntermediateDirectories:true)
    }
    static func configuration(_ rect:CGRect,size:CGSize,scale:CGFloat) throws -> SCStreamConfiguration {
        guard rect.width >= 28, rect.height >= 28, !rect.isInfinite, !rect.isNull,
              CGRect(origin:.zero,size:size).contains(rect), scale.isFinite, (1...4).contains(scale)
        else { throw Failure.display }
        let configuration = SCStreamConfiguration()
        configuration.sourceRect = rect
        configuration.width = Int((rect.width*scale).rounded())
        configuration.height = Int((rect.height*scale).rounded())
        configuration.showsCursor = false
        configuration.capturesAudio = false
        configuration.captureResolution = .best
        return configuration
    }

    // Capture a single region on demand. Never start a stream or fall back
    // to a whole display. Drop results from an interrupted gesture or Space.
    static func take(_ rect:CGRect, display:CGDirectDisplayID, size:CGSize) async throws -> URL {
        guard CGPreflightScreenCaptureAccess() else { throw Failure.permission }
        let available = try await SCShareableContent.excludingDesktopWindows(false,onScreenWindowsOnly:true)
        try Task.checkCancellation()
        guard CGMainDisplayID() == display, CGDisplayBounds(display).size == size,
              let screen = available.displays.first(where:{ $0.displayID == display }) else { throw Failure.display }
        let mine = available.applications.filter { $0.processID == ProcessInfo.processInfo.processIdentifier }
        let filter = SCContentFilter(display:screen,excludingApplications:mine,exceptingWindows:[])
        let config = try configuration(rect,size:size,scale:CGFloat(filter.pointPixelScale))
        let image = try await SCScreenshotManager.captureImage(contentFilter:filter,configuration:config)
        try Task.checkCancellation()
        guard image.width == config.width, image.height == config.height,
              CGMainDisplayID() == display, CGDisplayBounds(display).size == size else { throw Failure.display }
        return try save(image,in:folder)
    }

    static func save(_ image:CGImage,in directory:URL) throws -> URL {
        let data = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(data,UTType.png.identifier as CFString,1,nil)
        else { throw Failure.encoding }
        CGImageDestinationAddImage(dest,image,nil)
        guard CGImageDestinationFinalize(dest) else { throw Failure.encoding }
        let stamp = DateFormatter()
        stamp.locale = Locale(identifier:"en_US_POSIX")
        stamp.dateFormat = "yyyy-MM-dd HH.mm.ss"
        let name = "Screenshot \(stamp.string(from:Date())) Fingermouse \(UUID().uuidString.prefix(8)).png"
        let file = directory.appendingPathComponent(name)
        try Task.checkCancellation()
        do {
            try prepareFolder(directory)
            try (data as Data).write(to:file,options:.withoutOverwriting)
            return file
        } catch { throw Failure.storage }
    }
}
