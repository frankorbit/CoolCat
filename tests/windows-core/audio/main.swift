// 频谱 / 鼓点 / 速度分析的对照测试（Swift 一侧）：和 Sources/AudioSpectrumAnalyzer.swift、MusicMonitor.swift 一起编译（run.sh），
// 不改 Sources 里的代码——SpectrumDSP 是 internal，直接 new 出来喂样本。
// 用法：audio-swift <信号目录>   读 C++ 生成的 manifest.txt + *.f32，按同样的块大小喂入，逐块打印快照。
import Accelerate
import Foundation

let dir = CommandLine.arguments[1]
let chunkPattern = [480, 441, 1024, 160, 2048, 7, 960, 4096, 333]

func g(_ v: Double) -> String { String(format: "%.9g", v) }
func readFloats(_ path: String) -> [Float] {
    let data = FileManager.default.contents(atPath: path)!
    return data.withUnsafeBytes { Array($0.bindMemory(to: Float.self)) }
}

var out = ""
out.reserveCapacity(1 << 24)

// 1. vDSP 的窗和 FFT 标度：Hann(NORM) 窗 + zrip + zvmags，给 C++ 的 RealFFT 对照
let fftInput = readFloats(dir + "/fft-input.f32")
for log2n in [10, 11, 12] {
    let n = 1 << log2n
    var window = [Float](repeating: 0, count: n)
    vDSP_hann_window(&window, vDSP_Length(n), Int32(vDSP_HANN_NORM))
    out += "window \(log2n) " + window.map { g(Double($0)) }.joined(separator: " ") + "\n"
    let setup = vDSP_create_fftsetup(vDSP_Length(log2n), FFTRadix(kFFTRadix2))!
    var real = [Float](repeating: 0, count: n / 2), imag = [Float](repeating: 0, count: n / 2)
    var power = [Float](repeating: 0, count: n / 2)
    let input = Array(fftInput[0..<n])
    real.withUnsafeMutableBufferPointer { rp in
        imag.withUnsafeMutableBufferPointer { ip in
            var split = DSPSplitComplex(realp: rp.baseAddress!, imagp: ip.baseAddress!)
            input.withUnsafeBufferPointer { b in
                b.baseAddress!.withMemoryRebound(to: DSPComplex.self, capacity: n / 2) { vDSP_ctoz($0, 2, &split, 1, vDSP_Length(n / 2)) }
            }
            vDSP_fft_zrip(setup, &split, 1, vDSP_Length(log2n), FFTDirection(FFT_FORWARD))
            vDSP_zvmags(&split, 1, &power, 1, vDSP_Length(n / 2))
        }
    }
    vDSP_destroy_fftsetup(setup)
    out += "power \(log2n) " + power.map { g(Double($0)) }.joined(separator: " ") + "\n"
}

// 2. 逐块喂信号
let manifest = try! String(contentsOfFile: dir + "/manifest.txt", encoding: .utf8)
for line in manifest.split(separator: "\n") {
    let parts = line.split(separator: " ")
    let name = String(parts[0])
    let sampleRate = Double(parts[1])!
    let samples = readFloats(dir + "/" + name + ".f32")
    let dsp = SpectrumDSP(sampleRate: sampleRate)
    var offset = 0, chunk = 0
    while offset < samples.count {
        let take = min(chunkPattern[chunk % chunkPattern.count], samples.count - offset)
        let beat = samples.withUnsafeBufferPointer { dsp.feed(UnsafeBufferPointer(rebasing: $0[offset..<(offset + take)])) }
        offset += take
        let s = dsp.snapshot()
        var fields = [name, String(chunk), String(offset), beat ? "1" : "0", String(s.beatSerial),
                      s.bpm.map { g(Double($0)) } ?? "nil", g(Double(s.level)), g(Double(s.bass)),
                      g(Double(s.beatConfidence)), s.secondsSinceBeat.map { g($0) } ?? "nil",
                      g(Double(s.arousal)), g(Double(s.rhythmStrength)), g(s.analysisDelay)]
        fields += s.bands.map { g(Double($0)) }
        out += fields.joined(separator: " ") + " | " + (s.tempoDebug ?? "nil") + "\n"
        chunk += 1
    }
}
FileHandle.standardOutput.write(out.data(using: .utf8)!)
