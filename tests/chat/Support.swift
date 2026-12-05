import AppKit
// The coordinator tests exercise production protocol and transports without rendering UI.
struct PetSpec: Codable, Equatable {}
extension CatProfile {
    static var mine: CatProfile { CatProfile(name: "测试猫", breed: "猫", coat: "", eye: "", petID: nil, accessory: "") }
}
final class VisitChatWindow: NSPanel {
    var onSend: ((String, @escaping (String?) -> Void) -> Void)?
    var onLeave: (() -> Void)?
    func update(_ state: VisitChatSnapshot) { fatalError("UI must remain disabled in coordinator tests") }
    func applyWindowBehavior() {}
    func dismiss() {}
}
