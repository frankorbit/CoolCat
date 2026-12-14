#pragma once
// Sources/VisitTripReport.swift 里 extension VisitCompanion 的那半：这趟串门遇到的事（logTrip）、一趟结束时整理成小报告
// （tripFinished）、贴小纸条（showTripNote / dismissTripNote / stepTripNote）、小本本这一页（notebookPage）。
// 不碰窗口的那半（常量、日记、拼报告文字、小本本怎么拼）在公共层 core/VisitTripReport.hpp。
// 只由 VisitCompanion.hpp 末尾 include（模板成员的定义）。

namespace coolcat {

/// 在同事家遇到事了：记一笔；吃了亏就在空座位上贴张纸条（你一抬头就看到）
/// - Returns: 贴了纸条（纸条上已经写着这件事，调用方就别再冒一样的气泡，两个会叠在一起）
template <class P>
bool VisitCompanionT<P>::logTrip(const std::function<void(VisitTripLog&)>& update) {
    if (!trip_) return false;
    Trip current = *trip_;
    update(current.log);
    setTrip(current);
    if (!current.log.gotHurt()) return false;
    showTripNote(VisitTripReport::alertHeader(current.hostName), current.log.lines(), false, alertNoteDuration);
    return true;
}

/// 一趟串门结束了（trip 变成 nil 的那一刻）：记进小本本，整理成小报告跟着猫回来
template <class P>
void VisitCompanionT<P>::tripFinished(const Trip& ended) {
    const std::optional<VisitTripReport::Report> report =
        VisitTripReport::finishTrip(ended.log, ended.hostName, now(), tripHistory);
    if (!report) return;
    showTripNote(report->header, report->lines, true, report->duration);
}

template <class P>
void VisitCompanionT<P>::showTripNote(const std::string& header, const std::vector<std::string>& lines, bool home,
                                      double duration) {
    std::string text;
    std::string joined;
    for (size_t i = 0; i < lines.size(); ++i) {
        text += (i ? "\n" : "") + lines[i];
        joined += (i ? "；" : "") + lines[i];
    }
    VisitBubbleContent content = bubbleContent(header, text, false, true, VisitBubbleStyle::openedLetter);
    content.isTripReport = true;
    if (!tripNote || tripNote->content != content) {
        if (onTripNote) onTripNote(header + "｜" + joined);
    }
    if (tripNote) {
        VisitTripNote note = *tripNote;
        if (note.content == content && note.home == home) return;
        // 内容变了：重新拆一次信封，让你注意到又出了事
        note.bubble->update(content);
        note.bubble->setOpenProgress(0);
        note.content = content;
        note.age = 0;
        note.home = home;
        note.duration = duration;
        tripNote = note;
        return;
    }
    auto bubble = std::make_shared<Bubble>();
    bubble->update(content);
    bubble->setOpenProgress(0);
    bubble->onDismiss = [this] { dismissTripNote(); };
    VisitTripNote note;
    note.bubble = bubble;
    note.content = content;
    note.home = home;
    note.duration = duration;
    tripNote = note;
}

template <class P>
void VisitCompanionT<P>::dismissTripNote() {
    if (tripNote) tripNote->bubble->orderOut();
    tripNote.reset();
}

/// 推小纸条一帧
/// - anchor: 猫头顶在哪、在哪块屏幕里、贴屏幕边时淡掉多少（和回话气泡一样跟着猫）
/// - seat: 空座位上方（猫还在外面时贴这儿）
/// - yieldToReply: 回话气泡正开着：小报告先等等，别叠在一起
template <class P>
void VisitCompanionT<P>::stepTripNote(float elapsed, const HomeBubbleAnchor& anchor, const HomeBubbleAnchor& seat,
                                      bool catIsHome, bool yieldToReply) {
    if (!tripNote) return;
    VisitTripNote note = *tripNote;
    const HomeBubbleAnchor& target = note.home ? anchor : seat;
    const bool waiting = note.home && (yieldToReply || (target.edgeAlpha < 0.95f && !catIsHome && note.age == 0));
    if (waiting) {
        if (note.bubble->isVisible()) note.bubble->orderOut();
        return;
    }
    if (note.age < bubbleRevealTotal || !note.bubble->isHovered()) {
        note.age += static_cast<double>(elapsed);
    }
    if (note.age >= note.duration) {
        dismissTripNote();
        return;
    }
    const float openProgress =
        static_cast<float>(std::min(1.0, std::max(0.0, (note.age - bubbleClosedHold) / bubbleOpenDuration)));
    note.bubble->setOpenProgress(openProgress);
    const float timeAlpha = static_cast<float>(timedBubbleAlpha(note.age, note.duration));
    note.bubble->place(target.point, target.bounds, target.edgeAlpha * timeAlpha);
    tripNote = note;
}

// MARK: Notebook

/// 小本本这一刻的样子：自己的伤、记仇记恩、来过的客人、战绩、串门日记
template <class P>
NotebookPage VisitCompanionT<P>::notebookPage(const std::string& catName, Date date) const {
    return VisitTripReport::notebookPage(catName, date, memory, notebook, tripHistory);
}

}  // namespace coolcat
