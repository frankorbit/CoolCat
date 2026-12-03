// struct FightArt 的扭打成员声明（在 FightArt.hpp 的 struct FightArt { public: ... } 末尾 #include）。
// 只放成员声明（和要用到的嵌套类型、颜色）；定义在 FightBrawlArt.hpp / FightBrawlParts.hpp（struct 定义之后 include）。
// 依赖：Canvas、Pt、Color、BrawlFX / SplitMix（FightBrawlFX.hpp）要在 struct FightArt 之前声明好；Fighter 在 struct 开头。
// Swift 里的 private static 也照样声明成普通 static 成员；参数顺序照 Swift，ctx 挪到第一个（和 CatRenderer 一样）。

// MARK: - FightBrawlArt.swift

/// 烟尘摆在哪、多大、谁和谁（Swift 的元组 (Fighter, Fighter) → std::pair：.0 / .1 → first / second）
struct BrawlStage {
    Pt center;
    float radius = 0;
    std::pair<Fighter, Fighter> fighters;
};

static inline const Color cloudFill{0.97f, 0.95f, 0.91f, 1};
static inline const Color cloudShade{0.89f, 0.85f, 0.79f, 1};
static inline const Color cloudInk{0.50f, 0.44f, 0.38f, 1};
static inline const Color ink = Color::white(0.18f, 1);

/// 扭打这一帧
static void drawBrawl(Canvas& ctx, const BrawlFX& brawl, float time, const BrawlStage& stage);
/// 烟尘外面几道打转的动作线：一团东西在翻滚
static void drawSpinLines(Canvas& ctx, float motion, const BrawlStage& stage, float alpha);
/// 一团鼓鼓的烟：一圈圆疙瘩，边缘每秒「沸腾」12 次（像一张张手绘的），描深色边，里面几道打转的线
static void drawCloud(Canvas& ctx, float motion, float squash, float swell, const BrawlStage& stage);
/// 爪子、尾巴从烟里一伸一缩（先画，烟尘盖住根部）
static void drawPokes(Canvas& ctx, const BrawlFX& brawl, float motion, const BrawlStage& stage);
/// 烟里两双生气的眼睛，跟着烟打转；挨打那一下挤成「> <」
static void drawEyes(Canvas& ctx, const BrawlFX& brawl, float time, float motion, const BrawlStage& stage);
/// 重击：三道爪痕一道接一道划过烟尘，白热，慢慢冷却成橙红再淡掉
static void drawClaws(Canvas& ctx, const BrawlFX& brawl, float time, const BrawlStage& stage);
/// 「啪！」：爆炸星冲过头再抖两下，边缘一跳一跳，往外甩动作线，最后猛地缩没
static void drawBursts(Canvas& ctx, const BrawlFX& brawl, float time, const BrawlStage& stage);
/// 锯齿爆炸星：描黑边、黄身子、橙色芯，刺的长短每秒变 12 次
static void drawBurstStar(Canvas& ctx, Pt center, float radius, int boil, int seed);
/// 命中处往外甩的动作线：从中心飞出去、越飞越细
static void drawActionLines(Canvas& ctx, Pt center, float age, float radius, int seed);
/// 火星和毛：每下命中往外喷，带重力落下、转着圈、慢慢淡掉
static void drawDebris(Canvas& ctx, const BrawlFX& brawl, float time, const BrawlStage& stage);
/// 地上扬起的小尘团：从烟尘底下往两边滚开、变大、淡掉
static void drawDust(Canvas& ctx, const BrawlFX& brawl, float time, const BrawlStage& stage);
/// 最后「噗」地散开：一圈小星星往外蹦
static void drawPoofStars(Canvas& ctx, float progress, const BrawlStage& stage);

// MARK: - FightBrawlParts.swift

static void drawLimb(Canvas& ctx, Pt base, Pt tip, const Fighter& fighter, float scale);

/// 一条尾巴：从哪儿甩到哪儿（二次曲线）
struct TailCurve {
    Pt start;
    Pt control;
    Pt end;
};

static void drawTail(Canvas& ctx, const TailCurve& curve, const Fighter& fighter, float scale);
static void drawAngryEyes(Canvas& ctx, Pt center, const Color& color, bool squeezed, float scale);
/// 一撮毛：三根往外撇的小弧线
static void drawTuft(Canvas& ctx, Pt point, float angle, const Color& color, float scale);
/// 对峙：两只猫脑袋之间一道噼啪乱跳的闪电（每秒换 12 次形状、偶尔闪一下灭掉），中间迸几颗火星
static void drawTension(Canvas& ctx, float time, Pt start, Pt end);
/// 打完：烟尘散成几小团往外飘、淡掉
static void drawSettling(Canvas& ctx, float progress, const BrawlStage& stage);
/// 一颗五角小黄星
static void drawStar(Canvas& ctx, Pt center, float radius);
