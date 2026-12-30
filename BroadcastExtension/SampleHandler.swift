import ReplayKit
import Vision
import CoreImage
import Foundation
import AVFoundation

/// Stage-1 on-device analyzer. It only examines pixels delivered by ReplayKit;
/// it does not inspect game memory, network traffic, or automate game controls.
@objc(SampleHandler)
final class SampleHandler: RPBroadcastSampleHandler {
    private let suiteName = "group.com.example.PeacekeeperAdvisor"
    private var frameCount = 0
    private var lastAnalysis = Date.distantPast
    private let analysisInterval: TimeInterval = 0.5
    private let stateLock = NSLock()

    override func broadcastStarted(withSetupInfo setupInfo: [String : NSObject]?) {
        // Keep startup minimal/async: blocking here makes the system picker spin forever.
        DispatchQueue.global(qos: .utility).async { [weak self] in
            self?.publish(status: "屏幕广播已启动，等待游戏画面…", ocr: "", advice: "请切换到和平精英。")
            self?.speakForce("苟分参谋已启动")
        }
    }

    override func broadcastPaused() {
        publish(status: "屏幕广播已暂停", ocr: "", advice: "恢复广播后继续分析。")
    }

    override func broadcastResumed() {
        publish(status: "屏幕广播已恢复", ocr: "", advice: "正在等待下一帧画面。")
    }

    override func broadcastFinished() {
        publish(status: "屏幕广播已结束", ocr: "", advice: "本次分析已停止。")
    }

    override func processSampleBuffer(_ sampleBuffer: CMSampleBuffer,
                                      with sampleBufferType: RPSampleBufferType) {
        guard sampleBufferType == .video else { return }
        guard let pixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }

        stateLock.lock()
        frameCount += 1
        let count = frameCount
        let now = Date()
        let shouldAnalyze = now.timeIntervalSince(lastAnalysis) >= analysisInterval
        if shouldAnalyze { lastAnalysis = now }
        stateLock.unlock()
        guard shouldAnalyze else { return }

        let vision = FrameVision.analyze(pixelBuffer)
        let request = VNRecognizeTextRequest { [weak self] request, error in
            guard let self = self else { return }
            if let error = error {
                self.publish(status: "识别请求失败", ocr: error.localizedDescription,
                             advice: "请结束广播后重新启动；这不是游戏状态判断。", count: count)
                return
            }
            let observations = (request.results as? [VNRecognizedTextObservation]) ?? []
            let lines = observations.compactMap { $0.topCandidates(1).first?.string }
            let rawText = lines.joined(separator: "\n")
            let parsed = HUDTextParser.parse(rawText)
            let route = RouteAdvisor.advice(vision: vision, remaining: parsed.remainingPlayers)
            self.publish(status: "正在分析屏幕画面", ocr: rawText,
                         advice: route, count: count,
                         remaining: parsed.remainingPlayers,
                         zoneHint: vision.zoneText, enemyHint: vision.enemyText, routeHint: route)
            self.speakIfNeeded(route)
        }
        request.recognitionLevel = .fast
        request.usesLanguageCorrection = false
        request.minimumTextHeight = 0.012

        do {
            try VNImageRequestHandler(cvPixelBuffer: pixelBuffer, options: [:]).perform([request])
        } catch {
            publish(status: "画面分析失败", ocr: error.localizedDescription,
                    advice: "请检查广播状态后重试。", count: count)
        }
    }

    private lazy var synth = AVSpeechSynthesizer()
    private var lastSpoken = ""
    private var lastSpeakTime = Date.distantPast
    private func speakForce(_ text: String) {
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .voicePrompt, options: [.mixWithOthers, .duckOthers])
        try? AVAudioSession.sharedInstance().setActive(true)
        let u = AVSpeechUtterance(string: text)
        u.voice = AVSpeechSynthesisVoice(language: "zh-CN"); u.rate = 0.52; u.volume = 1.0
        synth.speak(u)
    }
    private func speakIfNeeded(_ text: String) {
        let now = Date()
        guard text != lastSpoken, now.timeIntervalSince(lastSpeakTime) > 12 else { return }
        lastSpoken = text; lastSpeakTime = now
        speakForce(text)
    }
    private func publish(status: String, ocr: String, advice: String, count: Int? = nil,
                         remaining: Int? = nil, zoneHint: String? = nil,
                         enemyHint: String? = nil, routeHint: String? = nil) {
        guard let defaults = UserDefaults(suiteName: suiteName) else { return }
        defaults.set(status, forKey: "status")
        defaults.set(ocr, forKey: "latestOCR")
        defaults.set(advice, forKey: "latestAdvice")
        defaults.set(Date().timeIntervalSince1970, forKey: "lastFrameTime")
        if let count = count { defaults.set(count, forKey: "frameCount") }
        if let remaining = remaining { defaults.set(remaining, forKey: "remainingPlayers") }
        else { defaults.removeObject(forKey: "remainingPlayers") }
        if let zoneHint = zoneHint { defaults.set(zoneHint, forKey: "zoneHint") }
        else { defaults.removeObject(forKey: "zoneHint") }
        if let v = enemyHint { defaults.set(v, forKey: "enemyHint") }
        if let v = routeHint { defaults.set(v, forKey: "routeHint") }
        defaults.synchronize()
        if let dir = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: suiteName) {
            let payload = [status, ocr, advice, zoneHint ?? "", enemyHint ?? ""].joined(separator: "\n---\n")
            try? payload.write(to: dir.appendingPathComponent("state.txt"), atomically: true, encoding: .utf8)
        }
        CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(), CFNotificationName("com.example.PeacekeeperAdvisor.state" as CFString), nil, nil, true)
    }
}

/// Conservative text-only heuristics. These are hints, not verified game-state
/// recognition. A future stage must calibrate against actual iPhone captures.
private enum HUDTextParser {
    struct Result {
        let remainingPlayers: Int?
        let zoneHint: String?
        let advice: String
    }

    static func parse(_ text: String) -> Result {
        let remaining = firstCapture(in: text,
            patterns: ["(?:剩余|存活|alive|remaining)\\s*[:：]?\\s*(\\d{1,3})",
                       "(\\d{1,3})\\s*(?:人|名)?\\s*(?:剩余|存活|alive|remaining)"])
            .flatMap(Int.init)
        let lower = text.lowercased()
        var zone: String? = nil
        if lower.contains("安全区") || lower.contains("safe zone") {
            zone = "画面中检测到安全区相关文字；位置尚未识别。"
        } else if lower.contains("毒圈") || lower.contains("blue zone") {
            zone = "画面中检测到圈外/蓝圈相关文字；请人工确认。"
        }

        let advice: String
        if remaining != nil && remaining! <= 15 {
            advice = "识别到剩余人数可能较少。建议减少暴露和主动交战；请核对 HUD 数字。"
        } else if zone != nil {
            advice = "检测到安全区相关文字。请查看小地图和倒计时，结合路线决定是否转移。"
        } else if text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            advice = "已收到游戏画面，但暂未识别到可用 HUD 文字。"
        } else {
            advice = "已完成文字扫描；当前信息不足以判断安全区或敌情，建议以游戏画面为准。"
        }
        return Result(remainingPlayers: remaining, zoneHint: zone, advice: advice)
    }

    private static func firstCapture(in text: String, patterns: [String]) -> String? {
        for pattern in patterns {
            guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else { continue }
            let range = NSRange(text.startIndex..<text.endIndex, in: text)
            guard let match = regex.firstMatch(in: text, options: [], range: range),
                  match.numberOfRanges > 1,
                  let captureRange = Range(match.range(at: 1), in: text) else { continue }
            return String(text[captureRange])
        }
        return nil
    }
}

/// Pixel heuristics on ReplayKit frames: minimap safe-zone ring (white/blue),
/// red enemy markers / damage direction arcs, and compass route advice.
/// Calibrated roughly for Peace Elite landscape HUD; reports confidence text.
struct VisionResult {
    var zoneText: String
    var enemyText: String
    var zoneDirection: String?   // compass dir toward safe-zone center
    var zoneDistance: Double     // 0 near .. 1 far (relative)
    var insideZone: Bool?
    var enemyDirections: [String]
    var enemyCount: Int
}

enum FrameVision {
    static func analyze(_ pb: CVPixelBuffer) -> VisionResult {
        CVPixelBufferLockBaseAddress(pb, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(pb, .readOnly) }
        let w = CVPixelBufferGetWidth(pb), h = CVPixelBufferGetHeight(pb)
        guard let base = CVPixelBufferGetBaseAddress(pb), w > 100, h > 100 else {
            return VisionResult(zoneText: "画面太小，无法分析小地图", enemyText: "未分析", zoneDirection: nil, zoneDistance: 0, insideZone: nil, enemyDirections: [], enemyCount: 0)
        }
        let bpr = CVPixelBufferGetBytesPerRow(pb)
        let fmt = CVPixelBufferGetPixelFormatType(pb)
        let isBGRA = fmt == kCVPixelFormatType_32BGRA
        func px(_ x: Int, _ y: Int) -> (Int, Int, Int) {
            let p = base.advanced(by: y * bpr + x * 4).assumingMemoryBound(to: UInt8.self)
            return isBGRA ? (Int(p[2]), Int(p[1]), Int(p[0])) : (Int(p[0]), Int(p[1]), Int(p[2]))
        }
        // Minimap: top-left square, approx x 1.5%-23% of width (landscape), y 2%-40% height
        let mx0 = Int(Double(w) * 0.015), mx1 = Int(Double(w) * 0.23)
        let my0 = Int(Double(h) * 0.02), my1 = my0 + (mx1 - mx0)
        let cx = Double(mx0 + mx1) / 2, cy = Double(my0 + min(my1, h - 1)) / 2
        var ringX = 0.0, ringY = 0.0, ringN = 0, blueN = 0, total = 0
        var y = my0
        while y < min(my1, h) {
            var x = mx0
            while x < mx1 {
                let (r, g, b) = px(x, y); total += 1
                let white = r > 225 && g > 225 && b > 225
                let blueRing = b > 170 && b - r > 60 && g > 90
                if white { ringX += Double(x); ringY += Double(y); ringN += 1 }
                if blueRing { blueN += 1 }
                x += 3
            }
            y += 3
        }
        var zoneDir: String? = nil, zoneDist = 0.0, inside: Bool? = nil
        var zoneText = "小地图未识别到安全区白圈，请确认小地图展开"
        if ringN > 40 {
            let rx = ringX / Double(ringN), ry = ringY / Double(ringN)
            let dx = rx - cx, dy = ry - cy
            let half = Double(mx1 - mx0) / 2
            zoneDist = min(1.0, (dx * dx + dy * dy).squareRoot() / half)
            // Ring pixels surrounding center => inside; centroid offset far => outside toward centroid
            inside = zoneDist < 0.35
            if zoneDist >= 0.12 { zoneDir = compass(dx: dx, dy: dy) }
            zoneText = inside! ? "小地图：大概率在安全区内，白圈中心偏移\(Int(zoneDist*100))%"
                               : "小地图：大概率在圈外，安全区中心在\(zoneDir ?? "前方")，相对距离\(Int(zoneDist*100))%"
            if blueN > total / 20 { zoneText += "；蓝圈占比高，尽快进圈" }
        }
        // Enemy red markers: scan center+edges, grid-cluster saturated red
        var cells = Set<Int>(); var redByDir: [String: Int] = [:]
        var yy = Int(Double(h) * 0.05)
        while yy < Int(Double(h) * 0.85) {
            var xx = Int(Double(w) * 0.05)
            while xx < Int(Double(w) * 0.95) {
                let (r, g, b) = px(xx, yy)
                if r > 180 && r - g > 90 && r - b > 90 {
                    // exclude minimap interior (own markers) top-left
                    if !(xx < mx1 && yy < my1) {
                        cells.insert((yy / 60) * 100 + xx / 60)
                        let d = compass(dx: Double(xx - w/2), dy: Double(yy - h/2))
                        redByDir[d, default: 0] += 1
                    }
                }
                xx += 4
            }
            yy += 4
        }
        let dirs = redByDir.filter { $0.value >= 8 }.sorted { $0.value > $1.value }.map { $0.key }
        let enemyText = dirs.isEmpty ? "未识别到红色敌方标记（不等于安全）"
            : "疑似敌方标记/受击方向：\(dirs.joined(separator: "、"))，红色簇\(cells.count)处，勿暴露"
        return VisionResult(zoneText: zoneText, enemyText: enemyText, zoneDirection: zoneDir,
                            zoneDistance: zoneDist, insideZone: inside,
                            enemyDirections: dirs, enemyCount: cells.count)
    }
    static func compass(dx: Double, dy: Double) -> String {
        let a = atan2(-dy, dx) * 180 / .pi  // screen y down
        switch a {
        case 67.5..<112.5: return "正前方(北)"
        case 22.5..<67.5: return "右前方(东北)"
        case -22.5..<22.5: return "右侧(东)"
        case -67.5..<(-22.5): return "右后方(东南)"
        case -112.5..<(-67.5): return "正后方(南)"
        case -157.5..<(-112.5): return "左后方(西南)"
        case 112.5..<157.5: return "左前方(西北)"
        default: return "左侧(西)"
        }
    }
}

enum RouteAdvisor {
    static func advice(vision v: VisionResult, remaining: Int?) -> String {
        var parts: [String] = []
        if let inside = v.insideZone {
            if inside {
                parts.append("在圈内：贴边找掩体，别站开阔地，提前看好下一圈转移路线")
            } else if let d = v.zoneDirection {
                let urgency = v.zoneDistance > 0.6 ? "距离远，立刻转移" : "开始向圈内转移"
                parts.append("\(urgency)：朝\(d)走，沿掩体/房区/反斜坡推进，避开大路和开阔地，进圈后立刻找新掩体")
            }
        } else {
            parts.append("安全区位置未识别：打开小地图确认白圈，提前转移别等毒逼")
        }
        if !v.enemyDirections.isEmpty {
            parts.append("敌情在\(v.enemyDirections.joined(separator: "、"))：先找掩体，别主动开枪暴露，能绕就绕")
        }
        if let r = remaining {
            if r <= 5 { parts.append("剩\(r)人决赛：极慢移动，贴边防侧后，不为击杀暴露") }
            else if r <= 10 { parts.append("剩\(r)人：进决赛准备，停搜物资，贴边隐蔽") }
            else if r <= 20 { parts.append("剩\(r)人：减少主动交战，保位置") }
        }
        return parts.joined(separator: "。") + "。"
    }
}
