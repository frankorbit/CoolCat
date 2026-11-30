import AppKit
import SwiftUI

// MARK: - Compose Mode

enum VisitComposeMode {
    case note(peerID: String, peerName: String, initialStyle: VisitNoteStyle = .envelope)
    case reply(visitorID: UUID, guestName: String, incomingNote: String?)
}

// MARK: - Controller

/// 给同事带话或给来串门的猫回话时弹出的轻量悬浮输入框
final class VisitComposeController: NSObject, NSWindowDelegate {
    private var panel: NSPanel?
    private var onCloseCallback: (() -> Void)?

    func present(mode: VisitComposeMode, onSubmit: @escaping (String, VisitNoteStyle) -> Void, onClose: (() -> Void)? = nil) {
        finishCloseCallback()
        onCloseCallback = onClose

        let hostPanel: NSPanel
        if let existing = panel {
            hostPanel = existing
        } else {
            let created = NSPanel(
                contentRect: NSRect(x: 0, y: 0, width: 396, height: 260),
                styleMask: [.titled, .closable, .fullSizeContentView],
                backing: .buffered,
                defer: false
            )
            created.level = .floating
            created.isReleasedWhenClosed = false
            created.titlebarAppearsTransparent = true
            created.titleVisibility = .hidden
            created.hidesOnDeactivate = false
            created.delegate = self
            panel = created
            hostPanel = created
        }

        let view = VisitComposeView(
            mode: mode,
            onSubmit: { [weak self] text, style in
                self?.closeAndNotify(after: { onSubmit(text, style) })
            },
            onCancel: { [weak self] in
                self?.dismiss()
            }
        )
        let hosting = NSHostingView(rootView: view)
        hostPanel.contentView = hosting
        let fit = hosting.fittingSize
        hostPanel.setContentSize(NSSize(width: 396, height: max(220, fit.height)))

        let screen = NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) } ?? NSScreen.main
        if let visible = screen?.visibleFrame {
            let size = hostPanel.frame.size
            let origin = CGPoint(
                x: visible.midX - size.width / 2,
                y: visible.midY - size.height / 2 + 40
            )
            hostPanel.setFrameOrigin(origin)
        } else {
            hostPanel.center()
        }

        NSApp.activate(ignoringOtherApps: true)
        hostPanel.makeKeyAndOrderFront(nil)
    }

    func dismiss() {
        panel?.orderOut(nil)
        finishCloseCallback()
    }

    func windowWillClose(_ notification: Notification) {
        finishCloseCallback()
    }

    private func closeAndNotify(after action: () -> Void) {
        panel?.orderOut(nil)
        action()
        finishCloseCallback()
    }

    private func finishCloseCallback() {
        let cb = onCloseCallback
        onCloseCallback = nil
        cb?()
    }
}

// MARK: - SwiftUI View

private struct VisitComposeView: View {
    let mode: VisitComposeMode
    let onSubmit: (String, VisitNoteStyle) -> Void
    let onCancel: () -> Void

    @State private var text = ""
    @State private var focusTrigger = 1
    @State private var selectedStyle: VisitNoteStyle

    init(mode: VisitComposeMode, onSubmit: @escaping (String, VisitNoteStyle) -> Void, onCancel: @escaping () -> Void) {
        self.mode = mode
        self.onSubmit = onSubmit
        self.onCancel = onCancel
        if case .note(_, _, let initialStyle) = mode {
            _selectedStyle = State(initialValue: initialStyle)
        } else {
            _selectedStyle = State(initialValue: .envelope)
        }
    }

    private var presets: [String] { CatSettings.shared.visitNotes }

    private var cleanedText: String? { VisitLetter.cleanNonEmpty(text) }

    private var cleanedCount: Int { cleanedText?.count ?? 0 }

    private var isReplyMode: Bool {
        if case .reply = mode { return true }
        return false
    }

    private var primaryTitle: String {
        switch mode {
        case .note:
            switch selectedStyle {
            case .envelope: return "💌 带话出发"
            case .fullScreen: return "📜 送大信纸"
            case .urgent: return "🚨 加急出发"
            }
        case .reply:
            return "让它带回去"
        }
    }

    private var primaryDisabled: Bool {
        cleanedText == nil
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            headerSection

            if !isReplyMode {
                stylePickerSection
            }

            VStack(alignment: .trailing, spacing: 4) {
                AutoFocusTextField(
                    text: $text,
                    placeholder: isReplyMode ? "写一句让小猫带回去的话…" : "写一句让小猫带过去的话（最多 \(VisitLetter.maxLength) 字）",
                    focusTrigger: focusTrigger,
                    onSubmit: submitIfAllowed,
                    onCancel: onCancel
                )
                .frame(height: 24)

                Text("\(cleanedCount)/\(VisitLetter.maxLength)")
                    .font(.system(size: 10.5))
                    .foregroundColor(.secondary)
            }

            presetSection

            HStack {
                Spacer()
                Button("取消", action: onCancel)
                    .keyboardShortcut(.cancelAction)
                Button(primaryTitle, action: submitIfAllowed)
                    .disabled(primaryDisabled)
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(.horizontal, 18)
        .padding(.top, 26)
        .padding(.bottom, 16)
        .frame(width: 396)
    }

    @ViewBuilder
    private var headerSection: some View {
        switch mode {
        case .note(_, let peerName, _):
            VStack(alignment: .leading, spacing: 3) {
                Text("让「\(CatProfile.mine.displayName)」给「\(peerName)」带话")
                    .font(.system(size: 13.5, weight: .semibold))
                Text(styleDescription)
                    .font(.system(size: 11.5))
                    .foregroundColor(selectedStyle == .urgent ? Color(red: 0.85, green: 0.22, blue: 0.19) : .secondary)
            }
        case .reply(_, let guestName, let incomingNote):
            VStack(alignment: .leading, spacing: 6) {
                Text("给来串门的「\(guestName)」回话")
                    .font(.system(size: 13.5, weight: .semibold))
                if let incomingNote, !incomingNote.isEmpty {
                    Text("它带话说：「\(incomingNote)」")
                        .font(.system(size: 11.5))
                        .foregroundColor(.secondary)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 6)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(
                            RoundedRectangle(cornerRadius: 7, style: .continuous)
                                .fill(Color.primary.opacity(0.06))
                        )
                }
            }
        }
    }

    private var styleDescription: String {
        switch selectedStyle {
        case .envelope: return "小猫叼着信封送过去，在对方头顶自动翻盖拆开展示"
        case .fullScreen: return "小猫跑过去坐下，在对方屏幕上铺开一张大信纸展示"
        case .urgent: return "🚨 在对方屏幕上连续弹出大片加急气泡占满屏幕，直到对方点收起或回话"
        }
    }

    private var stylePickerSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("带话样式")
                .font(.system(size: 11.5, weight: .medium))
                .foregroundColor(.secondary)
            HStack(spacing: 6) {
                ForEach(VisitNoteStyle.allCases, id: \.self) { style in
                    let active = selectedStyle == style
                    let tint = style == .urgent ? Color(red: 0.85, green: 0.22, blue: 0.19) : Color.accentColor
                    Button(action: { selectedStyle = style }) {
                        Text(style.title)
                            .font(.system(size: 11.5, weight: active ? .semibold : .regular))
                            .lineLimit(1)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .frame(maxWidth: .infinity)
                            .background(
                                RoundedRectangle(cornerRadius: 7, style: .continuous)
                                    .fill(active ? tint.opacity(0.18) : Color.primary.opacity(0.06))
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 7, style: .continuous)
                                    .stroke(active ? tint.opacity(0.75) : Color.clear, lineWidth: 1)
                            )
                            .foregroundColor(active ? tint : .primary)
                    }
                    .buttonStyle(PlainButtonStyle())
                }
            }
        }
    }

    private var presetSection: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack {
                Text("常用带话")
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundColor(.secondary)
                Spacer()
                if !presets.isEmpty {
                    Button(action: pickRandomPreset) {
                        Text("🎲 随机一句")
                            .font(.system(size: 11.5))
                    }
                    .buttonStyle(PlainButtonStyle())
                    .foregroundColor(.accentColor)
                }
            }

            if presets.isEmpty {
                Text("可在「设置 → 互动 → 串门」里添加常用带话")
                    .font(.system(size: 11))
                    .foregroundColor(.secondary)
            } else {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 130), spacing: 6)], alignment: .leading, spacing: 6) {
                    ForEach(presets, id: \.self) { phrase in
                        Button(action: { selectPreset(phrase) }) {
                            Text(phrase)
                                .font(.system(size: 11.5))
                                .lineLimit(1)
                                .truncationMode(.tail)
                                .padding(.horizontal, 9)
                                .padding(.vertical, 4)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(
                                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                                        .fill(text == phrase ? Color.accentColor.opacity(0.18) : Color.primary.opacity(0.06))
                                )
                                .overlay(
                                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                                        .stroke(text == phrase ? Color.accentColor.opacity(0.55) : Color.clear, lineWidth: 1)
                                )
                        }
                        .buttonStyle(PlainButtonStyle())
                    }
                }
            }
        }
    }

    private func selectPreset(_ phrase: String) {
        text = phrase
        focusTrigger += 1
    }

    private func pickRandomPreset() {
        guard !presets.isEmpty else { return }
        let pool = presets.count > 1 ? presets.filter { $0 != text } : presets
        if let picked = pool.randomElement() {
            text = picked
            focusTrigger += 1
        }
    }

    private func submitIfAllowed() {
        guard let cleanedText else { return }
        onSubmit(cleanedText, selectedStyle)
    }
}

// MARK: - AppKit TextField (macOS 11+ & IME Safe)

private struct AutoFocusTextField: NSViewRepresentable {
    @Binding var text: String
    let placeholder: String
    let focusTrigger: Int
    let onSubmit: () -> Void
    let onCancel: () -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(parent: self)
    }

    func makeNSView(context: Context) -> NSTextField {
        let field = NSTextField()
        field.delegate = context.coordinator
        field.bezelStyle = .roundedBezel
        field.placeholderString = placeholder
        field.usesSingleLineMode = true
        field.lineBreakMode = .byTruncatingTail
        field.font = .systemFont(ofSize: 12.5)
        field.stringValue = text
        return field
    }

    func updateNSView(_ field: NSTextField, context: Context) {
        context.coordinator.parent = self
        let hasMarked = (field.currentEditor() as? NSTextView)?.hasMarkedText() ?? false
        if !hasMarked && field.stringValue != text {
            field.stringValue = text
        }
        if context.coordinator.lastFocusTrigger != focusTrigger {
            context.coordinator.lastFocusTrigger = focusTrigger
            DispatchQueue.main.async {
                guard let window = field.window else { return }
                window.makeFirstResponder(field)
                if let editor = field.currentEditor() as? NSTextView {
                    let end = (editor.string as NSString).length
                    editor.setSelectedRange(NSRange(location: end, length: 0))
                }
            }
        }
    }

    final class Coordinator: NSObject, NSTextFieldDelegate {
        var parent: AutoFocusTextField
        var lastFocusTrigger = 0

        init(parent: AutoFocusTextField) {
            self.parent = parent
        }

        func controlTextDidChange(_ obj: Notification) {
            guard let field = obj.object as? NSTextField else { return }
            if let editor = field.currentEditor() as? NSTextView, editor.hasMarkedText() {
                return
            }
            if field.stringValue.count > VisitLetter.maxLength {
                field.stringValue = String(field.stringValue.prefix(VisitLetter.maxLength))
            }
            parent.text = field.stringValue
        }

        func control(_ control: NSControl, textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
            if commandSelector == #selector(NSResponder.insertNewline(_:)) {
                parent.onSubmit()
                return true
            }
            if commandSelector == #selector(NSResponder.cancelOperation(_:)) {
                parent.onCancel()
                return true
            }
            return false
        }
    }
}
