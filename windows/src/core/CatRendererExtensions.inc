// class CatRenderer 的扩展成员声明（在 CatRenderer.hpp 的 class CatRenderer { public: ... } 里 #include）。
// 只放成员声明；定义在 CatAccessories.hpp / CatProps.hpp / HolidayArt.hpp（class 定义之后 include）。
// 依赖：Canvas、Pt、Path、CatPhysics、Snowfall 要在 class CatRenderer 之前声明好，
//       嵌套类型 NeckSilhouette 要在本文件被 include 的位置之前声明。
// Swift 里的 private static 也照样声明成普通 static 成员。

// MARK: - CatAccessories.swift

/// 脖子上的项圈或围巾：按实际脖子左右轮廓贴合，自然环绕在脖子外侧
static void drawNeckAccessory(Canvas& ctx, Pt center, const NeckSilhouette& neck, const CatPhysics& physics);
static void drawBell(Canvas& ctx, Pt hang, const CatPhysics& physics);
static void drawScarf(Canvas& ctx, const Path& band, const std::vector<Pt>& top, const std::vector<Pt>& bottom,
                      float midX, float halfW, float baseRingY, float dip, float yawShift,
                      const CatPhysics& physics);
/// 蝴蝶结：别在左耳根前面，跟着头 3D 转
static void drawBow(Canvas& ctx, Pt center, const CatPhysics& physics);
/// 墨镜：镜片贴在两只眼睛上；犯困时推到额头上
static void drawShades(Canvas& ctx, Pt center, const CatPhysics& physics);
/// 小猫推到桌上的礼物；收下后变小淡出，放太久也会淡出
static void drawGift(Canvas& ctx, const CatPhysics& physics);
static void drawToyMouse(Canvas& ctx);
static void drawYarn(Canvas& ctx);
static void drawFlower(Canvas& ctx);
static void drawFeather(Canvas& ctx);

// MARK: - CatProps.swift

/// 睡帽 / 圣诞帽：按头部椭球做成 3D，小巧地斜戴在两耳之间的头顶
static void drawNightCap(Canvas& ctx, Pt center, const CatPhysics& physics);
/// 爪子捧着的道具：画在右爪位置上方；抿一口时杯口朝嘴边倾斜
static void drawHeldProp(Canvas& ctx, const CatPhysics& physics);
/// 小鱼干：金黄鱼身 + 条纹 + 尾鳍 + 鱼眼；被咬掉的一端是一排圆弧缺口
static void drawFishTreat(Canvas& ctx, const CatPhysics& physics);
static void drawFish(Canvas& ctx, Pt center, int bites, float scale = 1, float angle = -0.12f, bool flipX = false);
/// 出爪：爪尖后面两道速度线
static void drawSwatStreak(Canvas& ctx, const CatPhysics& physics);
/// 身体左下方的电量小图标：低电量红色、充电绿色带闪电
static void drawBatteryBadge(Canvas& ctx, const CatPhysics& physics);
static void drawCombatBadge(Canvas& ctx, const CatPhysics& physics);

// MARK: - Holiday.swift（extension CatRenderer）

/// 画小雪：白色小圆点，左右轻轻晃
static void drawSnow(Canvas& ctx, const Snowfall& snow);
/// 圣诞礼盒：红盒子 + 金色丝带十字 + 蝴蝶结
static void drawPresent(Canvas& ctx);
/// 拐杖糖：红白条纹的弯钩
static void drawCandyCane(Canvas& ctx);
/// 侧身小猫的圣诞帽（头的局部坐标，r = 头半径，朝右）
static void drawSideSantaHat(Canvas& ctx, float r, float time);
