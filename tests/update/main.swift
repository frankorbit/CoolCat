import Foundation

let args = CommandLine.arguments
let data = try Data(contentsOf: URL(fileURLWithPath: args[1]))
if args.count == 3 {
    precondition((ReleaseUpdate(data) != nil) == (args[2] == "ok"))
} else {
    guard let update = ReleaseUpdate(data) else { fatalError("Missing macOS update") }
    try update.verifyArchive(URL(fileURLWithPath: args[2]))
    let candidate = URL(fileURLWithPath: args[3])
    let installed = URL(fileURLWithPath: args[4])
    try update.verifyApp(candidate, installed: installed, currentBuild: Int(args[5])!)
    precondition((try? update.verifyArchive(candidate.appendingPathComponent("Contents/Info.plist"))) == nil)
    precondition((try? update.verifyApp(candidate, installed: installed, currentBuild: Int.max)) == nil)
    print("Verified \(update.tag), ZIP digest, build guard, bundle ID and signing requirement")
}
