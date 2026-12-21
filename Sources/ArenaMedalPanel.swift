import AppKit
import SwiftUI

private struct OctagonSeal: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        for i in 0..<8 {
            let a = CGFloat(i)*(.pi/4) + .pi/8
            let radius = rect.width/(2*cos(CGFloat.pi/8))
            let point = CGPoint(x:rect.midX+radius*cos(a), y:rect.midY+radius*sin(a))
            if i == 0 { path.move(to:point) } else { path.addLine(to:point) }
        }
        path.closeSubpath()
        return path
    }
}

private struct ChampionMedal: View {
    let size: CGFloat
    private let gold = LinearGradient(gradient:Gradient(colors:[
        Color(red:1,green:0.94,blue:0.63), Color(red:0.96,green:0.62,blue:0.18),
        Color(red:1,green:0.88,blue:0.44), Color(red:0.81,green:0.39,blue:0.07)
    ]),startPoint:.topLeading,endPoint:.bottomTrailing)
    private let bronze = Color(red:0.51,green:0.22,blue:0.04)
    var body: some View {
        ZStack {
            ForEach([-1,1], id:\.self) { side in
                Path { p in
                    p.move(to:CGPoint(x:0,y:0))
                    for (x,y) in [(0.32,0.0),(0.32,0.57),(0.16,0.46),(0.0,0.57)] {
                        p.addLine(to:CGPoint(x:size*x,y:size*y))
                    }
                    p.closeSubpath()
                }
                .fill(Color(red:0.86,green:0.24,blue:0.17))
                .frame(width:size*0.32,height:size*0.57)
                .overlay(Rectangle().fill(gold).frame(width:size*0.04,height:size*0.47))
                .rotationEffect(.degrees(Double(side)*(-19)))
                .offset(x:CGFloat(side)*size*0.21,y:size*0.39)
            }
            OctagonSeal().fill(bronze).offset(y:size*0.055)
            OctagonSeal().fill(gold)
            OctagonSeal().stroke(bronze.opacity(0.75),lineWidth:size*0.024).padding(size*0.08)
            OctagonSeal().stroke(Color.white.opacity(0.72),lineWidth:size*0.017).padding(size*0.105)
            Image(systemName:"pawprint.fill").resizable().scaledToFit()
                .foregroundColor(bronze).frame(width:size*0.52,height:size*0.52)
                .shadow(color:.white.opacity(0.8),radius:0,y:size*0.018)
        }
        .frame(width:size,height:size).padding(.bottom,size*0.26)
        .accessibilityHidden(true)
    }
}

struct ArenaMedalView: View {
    let week, rank: Int
    let medals: [BattleState.Medal]
    var back: () -> Void = {}
    private static let date: DateFormatter = {
        let d = DateFormatter()
        d.locale = Locale(identifier:"en_US_POSIX")
        d.timeZone = TimeZone(secondsFromGMT:28800)
        d.dateFormat = "yyyy.MM.dd"
        return d
    }()
    private func dates(_ start: Int) -> String {
        let a = Self.date.string(from:Date(timeIntervalSince1970:Double(start)))
        let b = Self.date.string(from:Date(timeIntervalSince1970:Double(start+6*86400)))
        return a + " – " + (a.prefix(4) == b.prefix(4) ? String(b.suffix(5)) : b)
    }
    private var crest: some View {
        ZStack {
            ForEach([-1,1],id:\.self) { side in
                ForEach(0..<7,id:\.self) { i in
                    let a = Double(i)*0.188
                    let x = CGFloat(side)*(35+sin(a)*58)
                    let y = 51.0-93*(1-cos(a))
                    Ellipse().fill(Color.butter).frame(width:8,height:19)
                        .rotationEffect(.degrees(Double(side)*(10-43*a)))
                        .offset(x:x,y:y)
                    Ellipse().fill(Color.orange).frame(width:7,height:17)
                        .rotationEffect(.degrees(Double(side)*(75-35*a)))
                        .offset(x:x+CGFloat(side)*11,y:y+6)
                }
                Image(systemName:"sparkles").foregroundColor(.butter)
                    .font(.system(size:19,weight:.bold)).offset(x:CGFloat(side)*73,y:-42)
            }
            ChampionMedal(size:91).shadow(color:.black.opacity(0.35),radius:5,y:4)
        }.frame(height:138)
    }
    var body: some View {
        CardShell(title:"周冠军奖章",link:"共 \(medals.count) 枚",back:back) {
            crest
            VStack(spacing:0) {
                HStack {
                    Text("本周").bold()
                    Text(dates(week)).font(.system(size:12,weight:.medium,design:.rounded))
                    Spacer()
                    Text(rank == 0 ? "未上榜" : "第 \(rank) 名").bold()
                }.padding(.horizontal,16).frame(height:42).background(Color.butter)
                if medals.isEmpty {
                    VStack(spacing:8) {
                        Image(systemName:"crown").font(.system(size:29)).foregroundColor(.orange)
                        Text("等待首枚冠军奖章").font(.system(size:16,weight:.bold))
                        Text("按胜场排名，同胜场时负场少的猫优先。")
                            .font(.system(size:12)).foregroundColor(.cocoa)
                    }.frame(maxWidth:.infinity,maxHeight:.infinity)
                } else {
                    ScrollView {
                        LazyVStack(spacing:0) {
                            ForEach(medals) { medal in
                                HStack(spacing:12) {
                                    ChampionMedal(size:29)
                                    VStack(alignment:.leading,spacing:3) {
                                        Text("八角笼之王").font(.system(size:14,weight:.bold))
                                        Text(dates(medal.weekStart)).font(.system(size:11,weight:.medium,design:.rounded))
                                            .foregroundColor(.cocoa)
                                    }
                                    Spacer()
                                    Text("\(medal.wins) 胜  \(medal.losses) 负").foregroundColor(.berry)
                                }.frame(height:60)
                                if medal.id != medals.last?.id { Divider() }
                            }
                        }.padding(.horizontal,15)
                    }
                }
            }
            .frame(width:324,height:224).background(Color.cream)
            .clipShape(RoundedRectangle(cornerRadius:18,style:.continuous))
            Text("北京时间每周一 00:00 结算，第一名获一枚奖章")
                .font(.system(size:12,weight:.medium)).foregroundColor(.white.opacity(0.88)).frame(height:38)
        }
    }
}

extension ArcadeCardPanel {
    func showMedals(_ state: BattleState, returning: @escaping () -> Void) {
        guard let week = state.weekStart, let medals = state.medals else { return }
        let content = ArenaMedalView(week:week,rank:state.myRank ?? 0,medals:medals,
                                     back:{ [weak self] in self?.returnToMenu() })
        present(content,title:"周冠军奖章",returning:returning)
    }
    func updateMedals(_ state: BattleState) {
        guard let view = contentView as? NSHostingView<ArenaMedalView>,
              let week = state.weekStart, let medals = state.medals else { return }
        let old = view.rootView
        if old.week != week || old.rank != (state.myRank ?? 0) || old.medals != medals {
            view.rootView = ArenaMedalView(week:week,rank:state.myRank ?? 0,medals:medals,back:old.back)
        }
    }
}
