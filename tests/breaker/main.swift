// Isolated WKWebView smoke test. No Keychain, production API, or user wallet.
import AppKit
import WebKit

final class CloudVisitClient {
    func refreshSocial() {}
    var onBreaker: (([String:Any]?) -> Void)?
    var last: [String:Any] = [:]
    var breaker: [String:Any]? = ["matches":[],"now":100,"fish":5,"coins":24,"price":8,
                                  "left":3,"ready":true,"friends":[["id":2,"name":"好友小橘"]]]
    func battleCommand(_ body:[String:Any],completion:@escaping (Result<Data,Error>)->Void) {
        last = body
        completion(.success(Data(#"{"ok":true,"id":"sample"}"#.utf8)))
    }
}
let app = NSApplication.shared
app.setActivationPolicy(.accessory)
let cloud = CloudVisitClient()
var shopping = false
let online = cloud.breaker
cloud.breaker = nil
let garage = BreakerWindow(cloud:cloud) { shopping = true }
garage.present()
let web = garage.contentView as! WKWebView
func waitFor(_ done: ()->Bool) {
    let deadline = Date().addingTimeInterval(12)
    while !done() && Date()<deadline {
        RunLoop.current.run(until:Date().addingTimeInterval(0.04))
    }
    precondition(done(),"Timed out")
}
func js(_ script:String)->String {
    var result:String?
    web.evaluateJavaScript(script) { value,error in
        if let error { print(error) }
        result = String(describing:value ?? "")
    }
    waitFor { result != nil }
    return result!
}
func snapshot(_ variable: String) {
    guard let path = ProcessInfo.processInfo.environment[variable] else { return }
    var done = false
    web.takeSnapshot(with:nil) { image,_ in
        let data = NSBitmapImageRep(data:image!.tiffRepresentation!)!.representation(using:.png,properties:[:])!
        try! data.write(to: URL(fileURLWithPath:path))
        done = true
    }
    waitFor { done }
}
if ProcessInfo.processInfo.environment["BREAKER_EXPECT_MISSING"] == "1" {
    let controls = web.subviews.compactMap { $0 as? NSStackView }.flatMap { $0.arrangedSubviews }
    precondition(controls.contains { ($0 as? NSButton)?.title == "重新加载" })
    precondition(controls.contains { ($0 as? NSTextField)?.stringValue.contains("缺少车库文件") == true })
    print("Missing garage shows recovery controls")
    exit(0)
}
waitFor { !web.isLoading && web.url != nil }
print(js("document.title"))
print(js("typeof start+' '+typeof window.breakerState"))
precondition(web.url?.isFileURL == true)
precondition(js("page === 'garage' && typeof start === 'function'") == "1")
snapshot("BREAKER_GARAGE_SNAPSHOT")
_ = js("document.getElementById('raceToggle').click()")
waitFor { js("document.getElementById('pit').innerText.includes('本机车库')") == "1" }
cloud.breaker = online
cloud.onBreaker?(online)
waitFor { js("document.getElementById('pit').innerText.includes('24 爪币')") == "1" }
_ = js("document.querySelector('#pit .pick').click()")
waitFor { cloud.last["action"] as? String == "invite" }
precondition(cloud.last["op"] as? String == "breaker" && cloud.last["car"] != nil)
_ = js("document.querySelector('#pit section button').click()")
waitFor { shopping }
garage.orderOut(nil)
garage.present()
cloud.breaker?["matches"] = [["phase":"carOpen","mine":-1,"id":"round","deadline":130,"stake":0,
    "names":["小橘","奶牛"],"hulls":["courier","wedge"],"pool":["redFish":2,"redFans":1,"blueFish":5,"blueFans":2],"eligible":true]]
cloud.onBreaker?(cloud.breaker)
waitFor { js("document.querySelectorAll('#pit .bet').length") == "2" }
_ = js("document.getElementById('pitNote').textContent=''")
snapshot("BREAKER_SNAPSHOT")
_ = js("document.querySelectorAll('#pit .amount')[2].click();document.querySelector('.blue.bet').click()")
waitFor { cloud.last["action"] as? String == "bet" }
precondition(cloud.last["stake"] as? Int == 3 && cloud.last["side"] as? Int == 1)
cloud.breaker = nil
cloud.onBreaker?(nil)
waitFor { js("document.querySelectorAll('#pit .bet').length") == "0" }
precondition(js("document.getElementById('pit').innerText.includes('本机车库')") == "1")
_ = js("document.getElementById('pitClose').click(); document.getElementById('go').click()")
precondition(js("page")=="fight")
_ = js("back();playOfficial({cars:[0,1].map(i=>({hull:blueprints[i].body,kit:build(i)})),result:{grid:3,win:1,reason:'时间到'}},['小橘','小黑'])")
precondition(js("page==='fight'&&officialPlayback!=null&&frames.length>0")=="1")
_ = js("back()")
precondition(js("page==='garage'&&officialPlayback===null")=="1")
print("WKWebView garage, Xiaoju, wallet, local fight and official replay passed")
