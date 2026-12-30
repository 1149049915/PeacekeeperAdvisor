import ReplayKit
import Foundation
@objc(SampleHandler)
final class SampleHandler: RPBroadcastSampleHandler {
    override func broadcastStarted(withSetupInfo setupInfo: [String : NSObject]?) {
        UserDefaults(suiteName: "group.com.example.PeacekeeperAdvisor")?.set("屏幕广播已启动", forKey: "status")
    }
    override func broadcastFinished() {
        UserDefaults(suiteName: "group.com.example.PeacekeeperAdvisor")?.set("屏幕广播已结束", forKey: "status")
    }
    override func processSampleBuffer(_ sampleBuffer: CMSampleBuffer, with sampleBufferType: RPSampleBufferType) {}
}
