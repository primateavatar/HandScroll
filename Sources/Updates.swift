import AppKit
import CryptoKit

struct AppRelease {
    enum Failure: Error { case invalid, install }
    static let key = "68Slau0ibzs0fEpS8rTSwVnWtoaHMmABlDpSK+EXFDommCMVXO8LNtSMXx4fS0obMWix1CCyRT9UPjjn8sClRw=="
    let version: String
    let size: Int
    let digest: String

    init(_ record: Data) throws {
        guard record.count <= 512, let text = String(data:record, encoding:.ascii) else { throw Failure.invalid }
        let f = text.components(separatedBy:"|")
        guard f.count == 7, f[0] == "Fingermouse/1", f[1] == "mac", f[4] == "1",
              f[2].wholeMatch(of: #/[0-9]{1,5}\.[0-9]{1,5}\.[0-9]{1,5}/#) != nil,
              let length = Int(f[3]), (1...32_000_000).contains(length),
              f[5].wholeMatch(of: #/[0-9a-f]{64}/#) != nil,
              let raw = Data(base64Encoded:Self.key), let sig = Data(base64Encoded:f[6]) else { throw Failure.invalid }
        let verifier = try P256.Signing.PublicKey(rawRepresentation:raw)
        let signature = try P256.Signing.ECDSASignature(rawRepresentation:sig)
        guard verifier.isValidSignature(signature, for:Data(f.prefix(6).joined(separator:"|").utf8))
        else { throw Failure.invalid }
        version=f[2]; size=length; digest=f[5]
    }
    static func hash(_ data:Data) -> String {
        SHA256.hash(data:data).map { String(format:"%02x",$0) }.joined()
    }
    func matches(_ data:Data) -> Bool { data.count == size && Self.hash(data) == digest }
    static func accepts(_ response:URLResponse, url:URL?, limit:Int, package:Bool) -> Bool {
        guard let http=response as? HTTPURLResponse, let url, url.scheme=="https",
              url.host=="fingermouse.app", http.url==url, http.statusCode==200,
              http.mimeType==(package ? "application/octet-stream" : "text/plain") else { return false }
        return http.expectedContentLength == NSURLSessionTransferSizeUnknown ||
            (http.expectedContentLength > 0 && http.expectedContentLength <= limit)
    }
    func newer(than old:String) -> Bool {
        old.split(separator:".").compactMap { Int($0) }.lexicographicallyPrecedes(
            version.split(separator:".").compactMap { Int($0) })
    }
}

// Use an atomic same-volume swap. Failure leaves the installed app in its original location.
struct StagedUpdate {
    let directory:URL
    let version:String
    var app:URL { directory.appendingPathComponent("HandScroll.app") }
    func remove(){try? FileManager.default.removeItem(at:directory)}
    static func run(_ path:String,_ args:[String]) throws {
        let task=Process()
        task.executableURL=URL(fileURLWithPath:path)
        task.arguments=args
        task.standardOutput=FileHandle.nullDevice
        task.standardError=FileHandle.nullDevice
        try task.run()
        task.waitUntilExit()
        guard task.terminationStatus == 0 else { throw AppRelease.Failure.invalid }
    }
    static func verify(_ url:URL, version:String) throws {
        let contents = url.appendingPathComponent("Contents")
        let metadata = contents.appendingPathComponent("Info.plist")
        for path in [url,contents,metadata,contents.appendingPathComponent("MacOS"),contents.appendingPathComponent("MacOS/HandScroll")] {
            guard (try path.resourceValues(forKeys:[.isSymbolicLinkKey])).isSymbolicLink == false else { throw AppRelease.Failure.invalid }
        }
        let info = try Data(contentsOf:metadata)
        let meta = try PropertyListSerialization.propertyList(from:info,format:nil) as? [String:Any]
        guard meta?["CFBundleIdentifier"] as? String == "ai.rexmachina.HandScroll",
              meta?["CFBundleShortVersionString"] as? String == version,
              meta?["CFBundleExecutable"] as? String == "HandScroll" else { throw AppRelease.Failure.invalid }
        let req = "anchor apple generic and identifier \"ai.rexmachina.HandScroll\" and certificate leaf[subject.OU] = \"DMW9L98R5K\" and certificate 1[field.1.2.840.113635.100.6.2.6] exists and certificate leaf[field.1.2.840.113635.100.6.1.13] exists"
        try run("/usr/bin/codesign",["--verify","--strict","--all-architectures","-R="+req,url.path])
    }
    static func stage(_ bytes:Data,_ release:AppRelease,_ target:URL) throws -> StagedUpdate {
        guard release.matches(bytes) else { throw AppRelease.Failure.invalid }
        let fm=FileManager.default
        let dir=try fm.url(for:.itemReplacementDirectory,in:.userDomainMask,appropriateFor:target,create:true)
        let item=StagedUpdate(directory:dir,version:release.version)
        do {
            let archive=dir.appendingPathComponent("release.zip")
            try bytes.write(to:archive,options:.withoutOverwriting)
            try run("/usr/bin/ditto",["-x","-k",archive.path,dir.path])
            try Self.verify(item.app,version:release.version)
            try run("/usr/sbin/spctl",["--assess","--type","execute",item.app.path])
            return item
        } catch { item.remove(); throw error }
    }
    static func swap(_ first:URL,_ second:URL) throws {
        guard renamex_np(first.path,second.path,UInt32(RENAME_SWAP)) == 0 else { throw AppRelease.Failure.install }
    }
    func install(on target:URL, current:String) throws {
        try Self.verify(target,version:current)
        try Self.verify(app,version:version)
        try Self.swap(target,app)
    }
}

private final class NoRedirect:NSObject,URLSessionTaskDelegate {
    func urlSession(_ session:URLSession, task:URLSessionTask, willPerformHTTPRedirection response:HTTPURLResponse,
                    newRequest request:URLRequest,completionHandler:@escaping (URLRequest?)->Void) {
        completionHandler(nil)
    }
}

@MainActor
final class AppUpdates {
    static let shared = AppUpdates()
    static let preference = "manualUpdatesOnly"
    var automatic:Bool { !UserDefaults.standard.bool(forKey:Self.preference) }
    private let current = Bundle.main.object(forInfoDictionaryKey:"CFBundleShortVersionString") as? String ?? "0"
    private let target = Bundle.main.bundleURL
    private var pending:StagedUpdate?
    private var checking = false
    private var interactive = false
    private var generation = 0
    private var timer:Timer?
    private var installed:Bool {
        let parent=target.deletingLastPathComponent().standardizedFileURL.path
        return ["/Applications",NSHomeDirectory()+"/Applications"].contains(parent)
    }
    func start(){
        guard installed else { return }
        timer=Timer.scheduledTimer(withTimeInterval:86400,repeats:true){ _ in
            Task { @MainActor in self.check(manual:false) }
        }
        DispatchQueue.main.asyncAfter(deadline:.now()+12){ self.check(manual:false) }
    }
    func toggle(){
        let previous=automatic
        UserDefaults.standard.set(previous,forKey:Self.preference)
        if previous { generation+=1; pending?.remove();pending=nil }
        else { check(manual:false) }
    }
    private func show(_ text:String){
        let alert=NSAlert()
        alert.messageText="Fingermouse"
        alert.informativeText=text
        alert.addButton(withTitle:"OK")
        alert.runModal()
    }
    private func ready(_ version:String){show("Version \(version) is ready. It will install when you quit Fingermouse.")}
    func check(manual:Bool=true){
        guard manual || automatic else {return}
        if let item=pending { if manual {ready(item.version)}; return }
        if checking { interactive = interactive || manual;return }
        checking=true; interactive=manual
        let ticket=generation
        Task {
            defer { checking=false }
            do {
                let record=try await Self.get("",limit:512)
                let release=try AppRelease(record)
                guard generation==ticket else {return}
                if !release.newer(than:current) {
                    if interactive { show("You’re up to date. Fingermouse \(current)") }
                    return
                }
                guard installed,let executable=Bundle.main.executableURL else { throw AppRelease.Failure.install }
                let build=AppRelease.hash(try Data(contentsOf:executable))
                let bytes=try await Self.get("&digest="+release.digest+"&chunk=0",limit:release.size,build:build)
                let app=target
                let item=try await Task.detached(priority:.utility) { try StagedUpdate.stage(bytes,release,app) }.value
                guard generation==ticket else { item.remove();return }
                pending=item
                if interactive { ready(item.version) }
            }catch{
                if interactive && generation==ticket { SupportPage.updates.open() }
            }
        }
    }
    private nonisolated static func get(_ suffix:String,limit:Int,build:String?=nil) async throws -> Data {
        let config=URLSessionConfiguration.ephemeral
        config.httpShouldSetCookies=false
        config.httpCookieStorage=nil
        config.urlCredentialStorage=nil
        config.urlCache=nil
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        config.timeoutIntervalForResource=60
        let session=URLSession(configuration:config,delegate:NoRedirect(),delegateQueue:nil)
        defer { session.invalidateAndCancel() }
        var req=URLRequest(url:URL(string:"https://fingermouse.app/api/account?updates=mac"+suffix)!)
        req.setValue(build,forHTTPHeaderField:"X-Fingermouse-Build")
        let (stream,response)=try await session.bytes(for:req)
        guard AppRelease.accepts(response,url:req.url,limit:limit,package:build != nil) else {
            throw AppRelease.Failure.invalid
        }
        var data=Data();data.reserveCapacity(limit)
        for try await byte in stream {
            guard data.count<limit else { throw AppRelease.Failure.invalid }
            data.append(byte)
        }
        return data
    }
    func onQuit(){
        generation+=1;timer?.invalidate()
        guard let item=pending else {return}
        defer { item.remove() }
        do {try item.install(on:target,current:current)}
        catch { NSLog("Fingermouse could not replace the app. Keeping the current version.") }
    }
}
