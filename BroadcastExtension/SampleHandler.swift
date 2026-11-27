import ReplayKit
import QuartzCore

final class SampleHandler: RPBroadcastSampleHandler {
    private let encoder = FrameEncoder()
    private let analyzer = Analyzer()
    private let scheduleLock = NSLock()
    private let stopLock = NSLock()
    private let frameLock = NSLock()
    private var stopTimer: DispatchSourceTimer?
    private var frames: [(time: Double, image: Data)] = []
    private var lastSample = -Double.infinity
    private var nextSend = 0.0
    private var paused = false
    private var stopped = false

    override func broadcastStarted(withSetupInfo setupInfo: [String: NSObject]?) {
        ActivityLog.append("EXTENSION_ENTERED", message: "ReplayKit đã gọi BroadcastExtension")
        guard FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: PrototypeConfig.appGroup) != nil,
              let shared = UserDefaults(suiteName: PrototypeConfig.appGroup) else {
            ActivityLog.append("APP_GROUP_ERROR", message: "BroadcastExtension không mở được App Group")
            finishBroadcastWithError(NSError(domain: "ScreenSampler", code: 1,
                userInfo: [NSLocalizedDescriptionKey: "App Group chưa được cấu hình cho Broadcast Extension"]))
            return
        }
        let now = CACurrentMediaTime()
        frameLock.lock()
        frames.removeAll()
        frameLock.unlock()
        lastSample = -Double.infinity
        nextSend = now + PrototypeConfig.sendInterval
        paused = false
        stopped = false
        shared.set(false, forKey: "stopRequested")
        shared.set(true, forKey: "broadcastActive")
        shared.set(Date().addingTimeInterval(PrototypeConfig.sendInterval).timeIntervalSince1970, forKey: "nextAnalysisAt")
        shared.set("Đang lấy mẫu", forKey: "analysisStatus")
        shared.synchronize()
        ActivityLog.append("STARTED", message: "Broadcast đã bắt đầu")
        let timer = DispatchSource.makeTimerSource(queue: .main)
        timer.schedule(deadline: .now() + 0.25, repeating: 0.25)
        timer.setEventHandler { [weak self] in self?.checkStopRequested() }
        stopTimer = timer
        timer.resume()
    }

    override func broadcastPaused() {
        paused = true
        frameLock.lock()
        frames.removeAll()
        frameLock.unlock()
    }
    override func broadcastResumed() {
        paused = false
        scheduleLock.lock()
        nextSend = CACurrentMediaTime() + PrototypeConfig.sendInterval
        scheduleLock.unlock()
        frameLock.lock()
        frames.removeAll()
        frameLock.unlock()
    }
    override func broadcastFinished() {
        stopBroadcast(requestedByUser: false)
    }

    override func processSampleBuffer(_ sampleBuffer: CMSampleBuffer, with sampleBufferType: RPSampleBufferType) {
        stopLock.lock()
        let isStopped = stopped
        stopLock.unlock()
        guard sampleBufferType == .video, !paused, !isStopped else { return }
        if UserDefaults(suiteName: PrototypeConfig.appGroup)?.bool(forKey: "stopRequested") == true {
            stopBroadcast(requestedByUser: true)
            return
        }
        let now = CACurrentMediaTime()
        if now - lastSample >= 1.0 / Double(PrototypeConfig.videoFPS) {
            lastSample = now
            if let jpeg = encoder.encodeJPEG(from: sampleBuffer) {
                frameLock.lock()
                stopLock.lock()
                if !stopped { frames.append((now, jpeg)) }
                stopLock.unlock()
                frames.removeAll { now - $0.time >= PrototypeConfig.bufferSeconds }
                frameLock.unlock()
            }
        }
        scheduleLock.lock()
        guard now >= nextSend else { scheduleLock.unlock(); return }
        nextSend += PrototypeConfig.sendInterval
        if nextSend <= now { nextSend = now + PrototypeConfig.sendInterval }
        let next = nextSend
        scheduleLock.unlock()
        stopLock.lock()
        if !stopped {
            UserDefaults(suiteName: PrototypeConfig.appGroup)?.set(Date().addingTimeInterval(next - now).timeIntervalSince1970, forKey: "nextAnalysisAt")
        }
        let shouldSkip = stopped
        stopLock.unlock()
        guard !shouldSkip else { return }
        guard !analyzer.isBusy else { ActivityLog.append("SKIPPED", message: "Request trước chưa xong"); return }
        frameLock.lock()
        let snapshot = frames.map(\.image)
        frameLock.unlock()
        guard !snapshot.isEmpty else { ActivityLog.append("SKIPPED", message: "Bộ đệm trống"); return }
        analyzer.prepare(snapshot: snapshot) { [weak self] uploadAt in
            guard let self else { return }
            self.stopLock.lock()
            if let uploadAt, !self.stopped {
                self.scheduleLock.lock()
                self.nextSend = uploadAt + PrototypeConfig.sendInterval
                let next = self.nextSend
                self.scheduleLock.unlock()
                UserDefaults(suiteName: PrototypeConfig.appGroup)?.set(Date().addingTimeInterval(next - CACurrentMediaTime()).timeIntervalSince1970, forKey: "nextAnalysisAt")
            }
            self.stopLock.unlock()
        }
    }
    private func checkStopRequested() {
        if UserDefaults(suiteName: PrototypeConfig.appGroup)?.bool(forKey: "stopRequested") == true {
            stopBroadcast(requestedByUser: true)
        }
    }

    private func stopBroadcast(requestedByUser: Bool) {
        stopLock.lock()
        guard !stopped else { stopLock.unlock(); return }
        stopped = true
        stopLock.unlock()
        stopTimer?.cancel()
        stopTimer = nil
        analyzer.stop()
        frameLock.lock()
        frames.removeAll()
        frameLock.unlock()
        let shared = UserDefaults(suiteName: PrototypeConfig.appGroup)
        shared?.set(false, forKey: "broadcastActive")
        shared?.removeObject(forKey: "nextAnalysisAt")
        shared?.set("Đã dừng", forKey: "analysisStatus")
        if requestedByUser {
            DispatchQueue.main.async { [weak self] in
                self?.finishBroadcastWithError(NSError(domain: "ScreenSampler", code: 0,
                    userInfo: [NSLocalizedDescriptionKey: "Broadcast stopped by user"]))
            }
        }
    }

}
