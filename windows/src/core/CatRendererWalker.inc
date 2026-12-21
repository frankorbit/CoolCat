// class CatRenderer 里满屏溜达那只侧身小猫的成员声明（在 CatRenderer.hpp 的 class CatRenderer { public: ... } 里 #include）。
// 只放成员声明（和要用到的嵌套类型、常量）；定义在 CatWalker.hpp / CatWalkerKick.hpp / CatWalkerInjuries.hpp /
// TrinketArt.hpp（class 定义之后 include）。
// 依赖：RoamPose / RoamEdge / RoamDirector（CatRoam.hpp）、Trinket（Trinkets.hpp）、FightInjury（VisitFight.hpp）、
//       FightArt（FightArt.hpp）、CatProfile（VisitProtocol.hpp）要在 class CatRenderer 之前 include 好。
// Swift 里的 private static 也照样声明成普通 static 成员；Swift 的具名元组换成小 struct（WalkerLimb、LegEnd、TurnMetrics、KickBodyPose）。

// MARK: - CatWalker.swift

static constexpr Size walkerCanvas{190, 190};
static constexpr Pt walkerFeet{95, 180};
/// 侧身小猫在屏幕上放大多少倍：让它和坐在键盘前的大头小猫一样大（画布坐标照旧）
static constexpr float walkerArtScale = 1.25f;
static float desktopMagnification(const std::string& petID) {
    return animation::vectorPet(petID) ? 1.65f : 1.f;
}

struct WalkerPose {
    RoamPose pose = RoamPose::stand;
    float poseAge = 0;
    std::optional<float> sitRemaining = std::nullopt;
    int trick=-1;
    float trickProgress=0;
    /// 步态相位（弧度）
    float phase = 0;
    /// 1 = 朝右，-1 = 朝左
    float facing = 1;
    /// 跳跃进度 0...1
    float air = 0;
    float time = 0;
    bool blink = false;
    /// 偷看：扒着哪条屏幕边、脑袋露出来多少
    std::optional<RoamEdge> peekEdge = std::nullopt;
    float peekReveal = 0;
    /// 底边偷看前往下沉的程度 0...1
    float sink = 0;
    /// 打盹：0 = 刚趴下，1 = 完全蜷成一团
    float curl = 0;
    /// 睡着了：闭眼、呼吸起伏、冒 Zzz
    bool asleep = false;
    /// 盯上光标：瞳孔放大成圆圆的大黑眼
    bool hunting = false;
    /// 圣诞季：戴圣诞帽
    bool santaHat = false;
    /// 举牌提醒：牌子上的字（第一行粗体，第二行小字）
    std::vector<std::string> signLines;
    /// 抖雪的进度 0...1（抖爪子 / 甩身子）
    float shake = 0;
    /// 0...1：爪子上沾的雪（爪子发白）
    float pawSnow = 0;
    /// 拨爪（把东西拨下桌）的进度 0...1
    float tap = 0;
    /// 嘴里叼着的东西
    std::optional<Trinket> trinket;
    /// 平滑跑动融合 0...1、移动融合 0...1、蹲跳进度 0...1、落地/急刹进度 0...1、急刹滑行、转身缩放 (-1...1)
    std::optional<float> runBlend = std::nullopt;
    std::optional<float> moveBlend = std::nullopt;
    std::optional<float> crouchProgress = std::nullopt;
    std::optional<float> landProgress = std::nullopt;
    bool skidding = false;
    std::optional<float> turnScale = std::nullopt;
    /// 番茄钟陪你专注：身边摆着番茄计时器，表盘上是还剩的比例（1 = 刚开始）
    std::optional<float> focusLeft;
    /// 踢文件：开始了多久（秒）、往多高踢（弧度）
    float kickTime = 0;
    float kickAngle = 0;
    /// 吃小鱼干的进度（nil = 没在吃）
    std::optional<float> feedAge = std::nullopt;
    /// 打架打输了身上的伤（脑袋上的画进头里，身上的另外叠）
    std::unordered_set<FightInjury> injuries;
    /// 被摸头时的开心程度 0...1
    float petting = 0;
    /// 听歌跟拍摇摆的相位（nil = 没在跳）
    std::optional<float> musicBeat = std::nullopt;
    /// 飘出音符 ♪ / ♫
    bool musicNotes = false;
    /// 戴小耳机
    bool headphones = false;
};

/// 侧身小猫的配色：从主画面的取色工具里推出来，保证和坐着时是同一只猫
struct WalkerPalette {
    Color body;
    /// 肚皮（虎斑、双色）
    std::optional<Color> belly;
    /// 背上和头顶的色块（双色）
    std::optional<Color> back;
    /// 背上的条纹（虎斑）
    std::optional<Color> stripe;
    /// 三花的黑色块
    std::optional<Color> calico;
    /// 重点色的脸（暹罗、布偶）
    std::optional<Color> mask;
    Color legs;
    Color paws;
    Color ears;
    Color tail;
    Color outline;
    Color eye;
    std::optional<Color> earInner;
    bool cute = false;
    /// 尾巴上的两道环纹（和键盘前正脸猫同色；只有美短、橘白系有）
    std::optional<Color> tailBand = std::nullopt;
};

/// Swift 的 (limb: CGPath, paw: CGPath)：一条腿 + 爪子
struct WalkerLimb {
    Path limb;
    Path paw;
};

/// Swift 的 (end: CGPoint, fold: CGFloat)：爪子落在哪、腿弯多少
struct LegEnd {
    Pt end;
    float fold = 0;
};

/// Swift 的 (bodyDir:, bodyProfile:, localHeadYaw:)
struct TurnMetrics {
    float bodyDir = 1;
    float bodyProfile = 1;
    float localHeadYaw = 1;
};

static WalkerPalette walkerPalette(CatCoatTheme coat, EyeColorTheme eyeTheme);

// MARK: Draw

/// 爬窗框时的画布锚点（窗框上爪子贴着的那一点）：小猫转 90 度后横着占画布，锚点挪到靠窗框的那一侧
static Pt climbAnchor(bool wallOnRight);
static void drawWalker(Canvas& ctx, const WalkerPose& pose);
/// 尾巴上两道环纹：和键盘前正脸猫一样落在尾巴一半和四分之三处，沿三次曲线的中线横着画，裁在尾巴里
static void drawTailBands(Canvas& ctx, const Path& tail, Pt p0, Pt c1, Pt c2, Pt p3, const std::optional<Color>& color);
/// 地面接触影：腾空时变窄变淡，增加跃动纵深感
static void drawGroundShadow(Canvas& ctx, float centerX, float feetY, float width, float airLift, float alpha);
/// 算转身朝向：身体以缓动曲线过正面，脑袋比身子先领半步转过去
static TurnMetrics turnMetrics(const WalkerPose& pose);
static void drawMovingWalker(Canvas& ctx, const WalkerPose& pose, const WalkerPalette& pal, float profile = 1,
                             float headYaw = 1);
/// 奔跑烟尘、速度微风线与急刹滑行小烟团
static void drawRunEffects(Canvas& ctx, Pt feet, float centerY, float u, float runBlend, bool skidding,
                           float landProgress, bool isClimb);
/// 甩身子的漫画速度线：头两侧、背上几道短弧，表示甩得很快
static void drawShakeLines(Canvas& ctx, Pt head, Size body, float env, const Color& color);
static float walkerHeadRadius();

// 头形对齐键盘前的正脸猫：宽扁的大饼脸，两颊在眼睛下方最宽（单位 r）
static constexpr float walkerHeadHalfWidth = 1.13f;
static constexpr float walkerHeadHalfHeight = 0.80f;
/// 正脸猫头上的坐标（半脸宽 42.5）换算到漫游猫的 r
static constexpr float deskToWalkerHead = walkerHeadHalfWidth / 42.5f;

/// 宽扁圆头（侧脸的德文楔形头另画）
static Path walkerSkullPath(float r);
/// 头心到下巴的距离：项圈 / 围巾贴着下巴画
static float walkerChinDrop(float r);
/// 白嘴套：用正脸猫同一块白斑（额头一道细白线往下张开到嘴和下巴），3/4 侧脸时远侧压窄
static Path walkerMuzzlePath(float r, float faceX = 0, float yaw = 0);
/// 长毛猫两颊的蓬毛（同正脸猫的 drawCheekFluff）
static std::vector<Path> walkerCheekFluff(float r);
/// 漫游小猫脖子上的项圈 / 围巾（Swift 里 tailT 默认 0.22，后面还有不带默认值的参数，C++ 里调用方显式传）
static void drawWalkerNeckAccessory(Canvas& ctx, Pt back, Pt front, Pt control, float bellT, float tailT, Pt tailEnd,
                                    Pt tailControl, const WalkerPose& pose, float rBlend, float mBlend,
                                    float bellAngleBias = 0);
/// 3/4 视角 Q 版大头（Swift 里带默认值的参数可以跳着传，C++ 里调用方按顺序全部写出）
static void drawWalkerHead(Canvas& ctx, Pt center, const WalkerPose& pose, const WalkerPalette& pal, bool lookDown,
                           float earPin = 0, bool squint = false, float yaw = 1, float chewOpen = 0,
                           const std::vector<Path>& fuse = {}, const Affine& fuseCTM = Affine::identity());

// MARK: Peek

static void drawPeek(Canvas& ctx, RoamEdge edge, float reveal, const WalkerPose& pose, const WalkerPalette& pal);
/// 正脸大头：耳朵、花纹、圆眼高光、粉鼻子、ω 嘴、腮红、胡须
static void drawFrontHead(Canvas& ctx, Pt center, float r, float tilt, Pt look, bool blink, const WalkerPalette& pal,
                          bool santaHat = false);
/// 几块叠在一起的形状只描外轮廓：每块只描落在其他块外面的那段，重叠处不留线
static void strokeOuterOutline(Canvas& ctx, const std::vector<Path>& shapes, const Color& color, float width,
                               const std::vector<Path>& alsoOutside = {});
/// 沿二次曲线的渐细肢体：起点宽、终点窄，两端圆头
static Path taperedLimb(Pt start, Pt control, Pt end, float startWidth, float endWidth);
/// 侧身优雅坐姿
static void drawSittingWalker(Canvas& ctx, const WalkerPose& pose, const WalkerPalette& pal, float headYaw = 1);

// MARK: Nap

static Pt curledHeadCenter(float curl);
static void drawCurledWalker(Canvas& ctx, const WalkerPose& pose, const WalkerPalette& pal);
static void drawSleepZs(Canvas& ctx, Pt origin, float facing, float time);

// MARK: Focus Tomato

/// 番茄计时器的中心 x（画布坐标，朝右时在鼻尖前面）
static constexpr float focusTomatoX = 157;
static void drawFocusTomato(Canvas& ctx, float centerX, float groundY, float left, float appear);
static void drawTomatoBody(Canvas& ctx);
static void drawTomatoLeaves(Canvas& ctx);
static void drawTomatoDial(Canvas& ctx, Pt center, float radius, float left);

// MARK: Sign

/// 举牌：木棍立在鼻尖前面，前臂从肩膀自然弯曲向前抬起攥着（在项圈与脑袋下方，朝右）
static constexpr float signStickX = 135;
static constexpr float signBoardBottom = 40;

struct SignArmGeometry {
    float stickBottomY = 0;
    float sway = 0;
    Pt armStart;
    Pt armEnd;
    Path arm;
    Path paw;
    Rect pawRect;
};

static SignArmGeometry makeSignGeometry(const WalkerPose& pose, Pt feet, float wk, float limb, float breathe);
static void drawSignStick(Canvas& ctx, const SignArmGeometry& geo, const WalkerPalette& pal, float limb,
                          const std::function<void(const Path&, Pt, Pt)>& fillLimb,
                          const std::function<void(const Path&)>& fillPaw);
/// 牌子：米色小木牌 + 两行字，轻轻晃着引人注意。宽度按字算，不出画布
static void drawSignBoard(Canvas& ctx, const WalkerPose& pose);

// MARK: Visitor Co-op Overlays

static void drawSideHeadphones(Canvas& ctx, float r, const Color& accent, float yaw = 1);
static void drawVisitorFishOverlay(Canvas& ctx, const WalkerPose& pose, float age, std::optional<Pt> contact = {});
static void drawVisitorPetHearts(Canvas& ctx, const WalkerPose& pose);
static void drawVisitorMusicNotes(Canvas& ctx, const WalkerPose& pose, const Color& color);
static void drawSmallHeart(Canvas& ctx, Pt center, float size, float alpha);

// MARK: - CatWalkerKick.swift

using KickTiming = RoamDirector::Kick;

/// 踢腿那条腿：方向（从正下方往前转的弧度）、长度、弯曲程度
struct KickLeg {
    float alpha = 0;
    float length = 0;
    float fold = 0;
};

/// Swift 的 (tilt:, drop:)
struct KickBodyPose {
    float tilt = 0;
    float drop = 0;
};

/// 站着时腿略微向前，蓄力时往后上方收，踢完停在「90° + 仰角」附近
static constexpr float kickStandAlpha = 0.1f;
static constexpr float kickBackAlpha = -0.6f;
static constexpr float kickWindupLength = 22;
static constexpr float kickReachLength = 34;

static float smoothStep(float value);
static float mix(float from, float target, float amount);
/// 0...1 的缓出（甩腿：一开始最快）
static float easeOut(float value);
/// 某一段里走了多少（0...1）
static float progress(float time, float start, float end);
/// 踢到最高时腿的方向：仰角越大腿抬得越高（压缩一点，不至于竖成一根棍）
static float kickTopAlpha(float angle);
/// 身子：蓄力时后仰下沉，踢出去时往前一送，再慢慢回正
static KickBodyPose kickBody(float time);
/// 蓄力到踢出去这段眯着眼（使劲）
static bool kickFocused(float time);
static KickLeg kickLeg(float time, float angle, float rest);
/// 近侧前腿的爪子落在哪、弯多少（给走路那套画腿的代码用）
static LegEnd kickLegEnd(Pt joint, float groundY, float time, float angle);
/// 踢出去时爪子划过的两道弧线（深色描边 + 白芯：深色、浅色背景上都看得见）
static void drawKickSwoosh(Canvas& ctx, Pt shoulder, float groundY, float time, float angle);
/// 踢中那一下：爪尖前面炸开一颗黄色的「砰」星，带几道放射线
static void drawKickImpact(Canvas& ctx, Pt shoulder, float groundY, float time, float angle);

// MARK: - CatWalkerInjuries.swift

/// 一只眼睛：中心和横竖半径（头部局部坐标）
struct EyeShape {
    Pt center;
    float radiusX = 0;
    float radiusY = 0;
};

/// 画脑袋上的伤要知道的：头多大、脸的中线、转身朝向、有哪些伤
struct InjuredHead {
    float rad = 0;
    float faceX = 0;
    float yaw = 0;
    std::unordered_set<FightInjury> injuries;
};

static inline const Color bruiseColor{0.42f, 0.24f, 0.50f, 1};
static inline const Color swellRed{0.95f, 0.38f, 0.40f, 1};

/// 头上的包：两只耳朵中间、头顶往上鼓
static Rect bumpRect(float rad, float faceX);
/// 肿起来的脸颊：脸朝的那一侧、嘴边往外鼓出脑袋的轮廓
static Rect cheekRect(float rad, float faceX);
/// 让脑袋轮廓鼓出来的部分：和脑袋一起填色、一起描外轮廓
static std::vector<Path> injuryLobes(float rad, float faceX, const std::unordered_set<FightInjury>& injuries);
/// 鼓包里透出来的红（在脑袋的裁剪区里画，花纹、嘴套之后）
static void drawInjuryTints(Canvas& ctx, float rad, float faceX, const std::unordered_set<FightInjury>& injuries);
/// 熊猫眼的淤青：眼睛外面一圈青紫，往外慢慢淡掉；画在眼睛下层，不挡眼睛
static void drawBruise(Canvas& ctx, const EyeShape& eye, const std::vector<Path>& clip);
/// 被打的那只眼睛肿得眯起来：上眼皮（淤青色）盖下来三分之一
static void drawSwollenLid(Canvas& ctx, const EyeShape& eye, const Color& fur, const Color& outline);
/// 纱布、创可贴、包上的高光和「一跳一跳疼」的短线：叠在最上层
static void drawHeadDressings(Canvas& ctx, const InjuredHead& injured, const std::vector<Path>& head,
                              const Path& farEar, const Color& outline);
/// 头上缠一圈纱布：贴着脑门绕过去（裁在脑袋里），后脑勺露出一个结
static void drawHeadBand(Canvas& ctx, float rad, float yaw, const std::vector<Path>& head);
/// 后脑勺的结：两条小尾巴
static void drawBandageKnot(Canvas& ctx, float rad, float yaw);
/// 耳朵尖缠一圈纱布（裁在耳朵里，跟着耳朵的形状），渗一点红
static void drawEarBandage(Canvas& ctx, const Path& ear, float rad);
/// 包上冒的「一跳一跳疼」：三道往外放的短弧线
static void drawThrobs(Canvas& ctx, Pt center, float radius, const Color& color);
/// 一团往外淡掉的颜色
static void fillGlow(Canvas& ctx, Pt center, float radius, const Color& color);
/// 伤腿缠三圈绷带：裁在腿里、紧挨着爪子往上缠，腿抬起来绷带跟着走
static void drawLegBandage(Canvas& ctx, const WalkerLimb& leg, const Color& outline);
/// 打架烟尘里伸出来的爪子、尾巴用哪只猫的颜色（profile 为 nil = 你自己的猫）
static FightArt::Fighter fighterColors(const std::optional<CatProfile>& profile);

// MARK: - TrinketArt.swift

/// 画一个小东西：以它的中心为原点，画布 y 向下，单位和侧身小猫画布一样
static void drawTrinket(Canvas& ctx, Trinket kind);
static void drawPen(Canvas& ctx, const Rect& rect, const Color& outline);
static void drawEraser(Canvas& ctx, const Rect& rect, const Color& outline);
static void drawBottleCap(Canvas& ctx, const Rect& rect, const Color& outline);
static void drawPaperBall(Canvas& ctx, const Rect& rect, const Color& outline);
static void drawHairTie(Canvas& ctx, const Rect& rect, const Color& outline);
static void drawLetter(Canvas& ctx, const Rect& rect, const Color& outline);
// trinketImage(_:pointsPerUnit:pixelScale:) 返回 CGImage（建位图上下文），是平台相关的：Windows 那边在 win/ 里用
// 位图画布 + drawTrinket 实现同样的变换（先上下翻、按 pointsPerUnit × pixelScale 缩放、原点挪到中心）
/// 位图对应的大小（屏幕点，含四周留白）
static Size trinketImageSize(Trinket kind, float pointsPerUnit);
