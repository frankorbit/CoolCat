// class CatRenderer 里串门互动的成员声明（在 CatRenderer.hpp 的 class CatRenderer { public: ... } 里、
// CatRendererWalker.inc 之后 #include：要用 WalkerPose）。定义在 VisitorEffectArt.hpp（class 定义之后 include）。
// 依赖：VisitorLook（VisitInteraction.hpp）要在 class CatRenderer 之前 include 好。

// MARK: - VisitorEffectArt.swift（extension CatRenderer.WalkerPose）

/// pose.apply(look)：用互动的姿势盖掉漫游给的姿势（漫游这时是暂停的，它那边的偷看、打盹、跑动都不算）。
/// Swift 里是 WalkerPose 的 mutating func；WalkerPose 定义在 CatRendererWalker.inc，这里写成 CatRenderer 的 static 成员
static void apply(WalkerPose& pose, const VisitorLook& look);
