"""Build a freestanding copy of the Mac rig. Keep all animation math in Sources."""
from pathlib import Path
import sys
import re

src = Path(__file__).resolve().parents[2] / 'Sources'
dest = Path(sys.argv[1])
dest.mkdir(parents=True, exist_ok=True)

def section(name, start, end):
    data = (src / (name + '.swift')).read_text()
    a = data.index(start)
    return data[a:data.index(end, a)]

def cut(text, start, end, replacement=''):
    a = text.index(start)
    return text[:a] + replacement + text[text.index(end, a):]

def write(name, text):
    text = re.sub(r'^import .*$', '', text, flags=re.M)
    (dest / name).write_text(text)

keys = section('KeyMap', 'enum PhysicalKey:', '    /// Map USB')
keys = cut(keys, '    var badgeLabel:', '    var visualKey:').replace('String, Hashable, CaseIterable','Int')
layout = section('KeyMap','struct VisualKeycap','    static let lookup:')
layout = re.sub(r'    var legend:.*','',layout)
idle = section('Choreography','enum IdleAction:', '\n}') + '\n}'
idle = re.sub(r' = ".*"', '', idle.replace('String, CaseIterable','Int'))
springs = section('CatPhysics','struct Spring1D', '// MARK: - Particles')
trick = section('CatRoam','    enum Trick:', '    var allowsTricks')
write('Models.swift',keys+'}\n'+layout+'}\n'+idle+'\n'+springs+'\nextension RoamDirector {\n'+trick+'}\n')

for path in sorted(src.glob('Siamese*.swift')) + [src/'VectorCatSkin.swift']:
    name = path.stem
    if name.startswith('SiameseArena'):
        continue # Native fighter and effect layers are extracted below.
    s = path.read_text()
    if name == 'VectorCatSkin':
        s = cut(s,'enum VectorCatSkin:', '    enum Region', 'enum VectorCatSkin {\n    case siamese, calico, tiger\n')
        s = s.replace('let e = element.pointee', 'let e = element')
    if name == 'SiameseIdle':
        s = cut(s,'    private static let legends', '    private func drawDesk',
                '''    private func drawLegend(_ key: PhysicalKey, center: CGPoint, ink: CGColor) {
        g.send(.legend, [Double(key.rawValue),center.x,center.y] + ink.rgba)
    }
''')
        s = s.replace('element in\n            let e = element.pointee', 'e in')
        s = s.replace('[PhysicalKey: CGFloat] = [:]', 'Glow = .init()').replace('[PhysicalKey: CGFloat]','Glow')
    if name == 'SiameseActions':
        s = cut(s, '    var title:', '    var duration:')
    if name == 'SiameseDress':
        s = cut(s,'    init?(_ card:', '    func protect(')
        s = s.replace('Set<FightInjury>', '[FightInjury]').replace('CatSettings.shared.', 'physics.')
        s = s.replace('MyInjuries.shared.state.current(at: Date())', 'physics.injuries')
        s = s.replace('CatRenderer.walkerLook.accessory','p.accessory')
    if name == 'SiameseWalkArt':
        # The freestanding renderer has neither Foundation threads nor a shared paint cache.
        s = cut(s, 'final class DesktopSiamesePaints', 'extension SiameseInk {')
        s = re.sub(r'^.*DesktopSiamesePaints.current .*$', '', s, flags=re.M)
        s = re.sub(r'DesktopSiamesePaints.current\?.*? \?\? make\(\)', 'make()', s)
    if name == 'SiameseRunArt':
        # The Windows Canvas composites source-over. Keep the base opaque during the dissolve.
        s = s.replace('setAlpha(1 - amount)', 'setAlpha(1)').replace('setBlendMode(.plusLighter)', '')
    if name == 'SiamesePet':
        s = cut(s,'    static let id =','    static let desk')
        s = cut(s,'    static func hitTest(', '    func draw(in ctx:')
        s = s.replace('static func head(in physics:', 'func head(in physics:').replace('physics.siamese.', 'self.')
        s = s.replace('reaction.shift * pointsPerUnit','reaction.shift * Self.pointsPerUnit')
        s = s.replace('reaction.drop * pointsPerUnit','reaction.drop * Self.pointsPerUnit')
        s = s.replace('CatSettings.shared.', 'physics.')
    s = s.replace('KeyboardLayout.lookup[key.visualKey]', 'KeyboardLayout.keycaps.first(where: { $0.key == key.visualKey })')
    s = s.replace("init(_ p: CatRenderer.WalkerPose)", "init(walker p: CatRenderer.WalkerPose)").replace("SiameseDress(p)", "SiameseDress(walker:p)")
    write(path.name, s.replace(r'.map(\.y)', '.map { $0.y }'))

write('LimbSpan.swift', (src / 'LimbSpan.swift').read_text())
fields = (src.parent/'windows/src/core/VectorFields.inc').read_text()
names = re.findall(r'^VC_FIELD\((\w+)\)', fields, re.M)
write('Fields.swift','struct Input {\n    let data: UnsafePointer<Double>\n' +
      ''.join(f'    var {field}: Double {{ data[{i}] }}\n' for i,field in enumerate(names)) +
      f'    var extra: UnsafePointer<Double> {{ data + {len(names)} }}\n}}\n')

# Keep native tiger combat on the same clock and curves as the Mac. The
# Windows stage owns the opponent, camera, typography and match scheduling.
arena = (src/'SiameseArena.swift').read_text()
pose = arena[arena.index('    struct Moment {'):]
pose = cut(pose, '        // The opponent makes', '        var focus:')
pose = cut(pose, '        // A defender with', '        struct Pose {')
art = section('SiameseArenaArt','    private let ice','// Close-up reaction')
art = cut(art, '    static func lights', '    private func star(')
art = cut(art, '    func defender()', '        local {\n            let p = m.pose', '    func fighter() {\n')
art = art.replace('CatRenderer.rgb(hex, max(0, min(1, alpha))).cgColor',
                  'CGColor(red: Double(hex >> 16)/255, green: Double((hex >> 8) & 255)/255, blue: Double(hex & 255)/255, alpha: max(0,min(1,alpha)))')
# Apply the same tint only to the echo's paint operations.
art = art.replace('        pose.rig.drawLive', '        g.icyEcho = true\n        pose.rig.drawLive')
art = cut(art, '        g.setBlendMode(.sourceAtop)', '        g.endTransparencyLayer()', '        g.icyEcho = false\n')
mix = (src/'FightBrawlFX.swift').read_text()
write('ArenaFighter.swift', mix[mix.index('struct SplitMix {'):] + '''
enum SiameseArena {
    enum Move: Int { case dodge = 1, claws, moon, counter, finale }
    struct Cue {
        let move: Move
        let start, hit, end: Double
        let closeUp = true
    }
''' + pose + '''
struct VectorArenaFighter {
    let g: CGContext
    let m: SiameseArena.Moment
    let facing: CGFloat
    let dress: SiameseDress?
    let skin: VectorCatSkin
    let layout = (center: CGPoint.zero, unit: 1.0)
    let unit = 1.0
''' + art)
