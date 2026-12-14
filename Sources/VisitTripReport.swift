import AppKit
import Foundation

// MARK: - Note

/// 贴着的那张小纸条（信封气泡）
struct VisitTripNote {
    let bubble: VisitBubbleWindow
    var content: VisitBubbleContent
    var age: CFTimeInterval = 0
    /// 猫回来了：跟着猫走；还在外面：贴在空座位上
    var home: Bool
    /// 多久后自己收起来（鼠标停在上面时不算时间）
    var duration: CFTimeInterval
}

// MARK: - Companion

extension VisitCompanion {
    /// 在外面吃了亏的纸条：猫回来之前一直贴着（拴最多 10 分钟，留足余量）
    static let alertNoteDuration: CFTimeInterval = 15 * 60
    /// 吃了亏回来的小报告：贴 10 分钟，你离开电脑回来也看得到；点 × 收起
    static let hurtReportDuration: CFTimeInterval = 10 * 60
    /// 只是吃了鱼、打赢了架：看一眼就行
    static let happyReportDuration: CFTimeInterval = 30
    /// 小本本里留几趟
    static let tripHistoryLimit = 6

    /// 在同事家遇到事了：记一笔；吃了亏就在空座位上贴张纸条（你一抬头就看到）
    /// - Returns: 贴了纸条（纸条上已经写着这件事，调用方就别再冒一样的气泡，两个会叠在一起）
    @discardableResult
    func logTrip(_ update: (inout VisitTripLog) -> Void) -> Bool {
        guard var current = trip else { return false }
        update(&current.log)
        trip = current
        guard current.log.gotHurt else { return false }
        showTripNote(header: "⚠️ 你家猫在「\(current.hostName)」家", lines: current.log.lines, home: false,
                     duration: Self.alertNoteDuration)
        return true
    }

    /// 一趟串门结束了（trip 变成 nil 的那一刻）：记进小本本，整理成小报告跟着猫回来
    func tripFinished(_ ended: Trip) {
        var log = ended.log
        log.finish(at: Date())
        guard !log.isEmpty else { return }
        let lines = log.lines
        let record = VisitTripRecord(date: Date(), host: ended.hostName, lines: lines, gotHurt: log.gotHurt)
        tripHistory.insert(record, at: 0)
        if tripHistory.count > Self.tripHistoryLimit { tripHistory.removeLast() }
        let header = log.gotHurt ? "🤕 从「\(ended.hostName)」家回来了" : "😋 从「\(ended.hostName)」家回来了"
        showTripNote(header: header, lines: lines, home: true,
                     duration: log.gotHurt ? Self.hurtReportDuration : Self.happyReportDuration)
    }

    private func showTripNote(header: String, lines: [String], home: Bool, duration: CFTimeInterval) {
        let content = VisitBubbleContent(header: header, text: lines.joined(separator: "\n"), showReplyButton: false,
                                         showDismissButton: true, style: .openedLetter, isTripReport: true)
        if tripNote?.content != content { onTripNote?(header + "｜" + lines.joined(separator: "；")) }
        if var note = tripNote {
            guard note.content != content || note.home != home else { return }
            // 内容变了：重新拆一次信封，让你注意到又出了事
            note.bubble.update(content: content)
            note.bubble.setOpenProgress(0)
            note.content = content
            note.age = 0
            note.home = home
            note.duration = duration
            tripNote = note
            return
        }
        let bubble = VisitBubbleWindow()
        bubble.update(content: content)
        bubble.setOpenProgress(0)
        bubble.onDismiss = { [weak self] in self?.dismissTripNote() }
        tripNote = VisitTripNote(bubble: bubble, content: content, home: home, duration: duration)
    }

    func dismissTripNote() {
        tripNote?.bubble.orderOut(nil)
        tripNote = nil
    }

    /// 推小纸条一帧
    /// - Parameters:
    ///   - anchor: 猫头顶在哪、在哪块屏幕里、贴屏幕边时淡掉多少（和回话气泡一样跟着猫）
    ///   - seat: 空座位上方（猫还在外面时贴这儿）
    ///   - yieldToReply: 回话气泡正开着：小报告先等等，别叠在一起
    func stepTripNote(elapsed: CGFloat, anchor: HomeBubbleAnchor, seat: HomeBubbleAnchor, catIsHome: Bool,
                      yieldToReply: Bool) {
        guard var note = tripNote else { return }
        let target = note.home ? anchor : seat
        let waiting = note.home && (yieldToReply || (target.edgeAlpha < 0.95 && !catIsHome && note.age == 0))
        if waiting {
            if note.bubble.isVisible { note.bubble.orderOut(nil) }
            return
        }
        if note.age < Self.bubbleRevealTotal || !note.bubble.isHovered {
            note.age += Double(elapsed)
        }
        if note.age >= note.duration {
            dismissTripNote()
            return
        }
        let openProgress = CGFloat(min(1, max(0, (note.age - Self.bubbleClosedHold) / Self.bubbleOpenDuration)))
        note.bubble.setOpenProgress(openProgress)
        let timeAlpha = Self.timedBubbleAlpha(age: note.age, duration: note.duration)
        note.bubble.place(aboveHead: target.point, in: target.bounds, alpha: target.edgeAlpha * timeAlpha)
        tripNote = note
    }

    // MARK: Notebook

    /// 小本本这一刻的样子：自己的伤、记仇记恩、来过的客人、战绩、串门日记
    func notebookPage(catName: String, at date: Date) -> NotebookPage {
        let state = MyInjuries.shared.state
        let injuries = state.current(at: date).sorted { $0.rawValue < $1.rawValue }
        let heal = injuries.isEmpty ? nil
            : state.healAt.map { max(1, Int(($0.timeIntervalSince(date) / 60).rounded(.up))) }
        var looks: [String: CatProfile] = [:]
        notebook.recentGuests.forEach { looks[$0.name] = $0.profile }
        return NotebookPage(catName: catName, date: date, injuries: injuries, healMinutes: heal,
                            friends: memory.friends(at: date), guests: notebook.recentGuests,
                            fightsWon: notebook.fightsWon, fightsLost: notebook.fightsLost, diary: tripHistory,
                            looks: looks)
    }
}

/// 气泡贴在哪：猫头顶（或空座位）的屏幕坐标、所在屏幕的可见范围、贴屏幕边时的淡出
struct HomeBubbleAnchor {
    let point: CGPoint
    let bounds: CGRect
    let edgeAlpha: CGFloat
}
