import SwiftUI
import ReplayKit
import UIKit

@main
struct PeacekeeperAdvisorApp: App {
    var body: some Scene {
        WindowGroup { ContentView() }
    }
}

struct ContentView: View {
    @State private var status = "尚未启动屏幕广播"
    @State private var latestText = "等待屏幕广播…"
    @State private var latestAdvice = "启动广播后，分析结果会显示在这里。"
    @State private var frameCount = 0
    @State private var lastFrame = "尚未收到画面"
    @State private var timer: Timer?

    private let shared = UserDefaults(suiteName: "group.com.example.PeacekeeperAdvisor")

    var body: some View {
        NavigationView {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Text("和平精英 · 苟分参谋")
                        .font(.title2.bold())
                        .frame(maxWidth: .infinity, alignment: .center)
                    Text("第一阶段原型：屏幕广播 + 本地文字识别")
                        .font(.footnote).foregroundColor(.secondary)
                        .frame(maxWidth: .infinity, alignment: .center)

                    BroadcastPicker()
                        .frame(height: 54)
                        .frame(maxWidth: .infinity)

                    GroupBox(label: Label("广播状态", systemImage: "dot.radiowaves.left.and.right")) {
                        Text(status).frame(maxWidth: .infinity, alignment: .leading)
                        Text(lastFrame).font(.caption).foregroundColor(.secondary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    GroupBox(label: Label("苟分提示", systemImage: "lightbulb")) {
                        Text(latestAdvice).frame(maxWidth: .infinity, alignment: .leading)
                    }
                    GroupBox(label: Label("识别到的屏幕文字", systemImage: "text.viewfinder")) {
                        Text(latestText.isEmpty ? "暂未识别到文字" : latestText)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .textSelection(.enabled)
                    }
                    Text("注意：当前是通用 OCR 与保守文字规则原型，不具备可靠的小地图安全区识别、敌人识别或自动寻路能力。提示可能误读，请以游戏画面为准。")
                        .font(.caption).foregroundColor(.secondary)
                }
                .padding()
            }
            .navigationBarTitleDisplayMode(.inline)
            .onAppear { startPolling() }
            .onDisappear { timer?.invalidate(); timer = nil }
        }
    }

    private func startPolling() {
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { _ in
            guard let shared = shared else { return }
            status = shared.string(forKey: "status") ?? "尚未启动屏幕广播"
            latestText = shared.string(forKey: "latestOCR") ?? "等待屏幕广播…"
            latestAdvice = shared.string(forKey: "latestAdvice") ?? "启动广播后，分析结果会显示在这里。"
            frameCount = shared.integer(forKey: "frameCount")
            let stamp = shared.double(forKey: "lastFrameTime")
            lastFrame = "分析帧计数：\(frameCount) · 最近更新：\(stamp > 0 ? Date(timeIntervalSince1970: stamp).formatted(date: .omitted, time: .standard) : "无")"
        }
    }
}

struct BroadcastPicker: UIViewRepresentable {
    func makeUIView(context: Context) -> RPSystemBroadcastPickerView {
        let picker = RPSystemBroadcastPickerView(frame: .zero)
        picker.preferredExtension = "com.example.PeacekeeperAdvisor.BroadcastExtension"
        picker.showsMicrophoneButton = false
        return picker
    }
    func updateUIView(_ uiView: RPSystemBroadcastPickerView, context: Context) {}
}
