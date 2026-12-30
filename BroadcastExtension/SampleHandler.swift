import ReplayKit
import Vision
import CoreImage
import Foundation

/// Stage-1 on-device analyzer. It only examines pixels delivered by ReplayKit;
/// it does not inspect game memory, network traffic, or automate game controls.
final class SampleHandler: RPBroadcastSampleHandler {
    private let suiteName = "group.com.example.PeacekeeperAdvisor"
    private var frameCount = 0
    private var lastAnalysis = Date.distantPast
    private let analysisInterval: TimeInterval = 0.5
    private let stateLock = NSLock()

    override func broadcastStarted(withSetupInfo setupInfo: [String : NSObject]?) {
        publish(status: "屏幕广播已启动，等待游戏画面…", ocr: "", advice: "请切换到和平精英。")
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
            self.publish(status: "正在分析屏幕画面", ocr: rawText,
                         advice: parsed.advice, count: count,
                         remaining: parsed.remainingPlayers,
                         zoneHint: parsed.zoneHint)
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

    private func publish(status: String, ocr: String, advice: String, count: Int? = nil,
                         remaining: Int? = nil, zoneHint: String? = nil) {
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
