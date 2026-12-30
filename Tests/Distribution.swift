// swiftc Sources/Updates.swift Tests/Distribution.swift -o /tmp/FingermouseUpdateTests
import Foundation
enum SupportPage { case updates; func open(){ fatalError("Unexpected network fallback") } }
@main struct DistributionTests {
    static func main() throws {
        let sample="Fingermouse/1|mac|2.9.0|4|1|9f86d081884c7d659a2feaa0c55ad015a3bf4f1b2b0b822cd15d6c15b0f00a08|DsRBk0MeeQdxXATJtQxiQ9QB/Ts2Fpz7G54VNUVKexbrm2paWQvNVlCeeFqqWoFJAj/1h9M6ENjp55THCg76ig=="
        let release=try AppRelease(Data(sample.utf8))
        precondition(release.newer(than:"2.8.3") && !release.newer(than:"2.9.0") && !release.newer(than:"2.10.0"))
        precondition(release.matches(Data("test".utf8)) && !release.matches(Data("tEst".utf8)))
        for bad in [sample+"|",sample.replacingOccurrences(of:"mac",with:"win"),
                    sample.replacingOccurrences(of:"2.9.0",with:"2.9.1"),"",String(repeating:"a",count:513)] {
            precondition((try? AppRelease(Data(bad.utf8))) == nil)
        }
        let feed = URL(string:"https://fingermouse.app/api/account?updates=mac")!
        func accepted(_ type:String, status:Int=200, length:String?="4", package:Bool=false, url:URL?=nil) -> Bool {
            var headers=["Content-Type":type]
            headers["Content-Length"]=length
            let response=HTTPURLResponse(url:url ?? feed,statusCode:status,httpVersion:nil,headerFields:headers)!
            return AppRelease.accepts(response,url:feed,limit:512,package:package)
        }
        precondition(accepted("text/plain; charset=us-ascii") && accepted("application/octet-stream",length:nil,package:true))
        precondition(!accepted("text/html") && !accepted("text/plain",package:true) && !accepted("text/plain",status:302))
        precondition(!accepted("text/plain",length:"513") && !accepted("text/plain",url:URL(string:"https://example.org/")))
        let fm=FileManager.default,root=fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try fm.createDirectory(at:root,withIntermediateDirectories:false)
        defer {try? fm.removeItem(at:root)}
        let a=root.appendingPathComponent("old.app"),b=root.appendingPathComponent("new.app")
        try fm.createDirectory(at:a,withIntermediateDirectories:false)
        let marker=a.appendingPathComponent("original")
        try Data("old".utf8).write(to:marker)
        precondition((try? StagedUpdate.swap(a,b)) == nil && fm.fileExists(atPath:marker.path))
        try fm.createDirectory(at:b,withIntermediateDirectories:false)
        try StagedUpdate.swap(a,b)
        precondition(fm.fileExists(atPath:b.appendingPathComponent("original").path))
        precondition((try? StagedUpdate.verify(b,version:"2.9.0")) == nil)
        let alias=root.appendingPathComponent("alias.app")
        try fm.createSymbolicLink(at:alias,withDestinationURL:b)
        do {
            try StagedUpdate.verify(alias,version:"2.9.0")
            preconditionFailure("Unexpected link accepted")
        } catch AppRelease.Failure.invalid { /* Refused before reading app metadata. */ }
        print("PASS signed release, response limits, version ordering, path checks and atomic install")
    }
}
