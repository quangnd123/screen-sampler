import ReplayKit
import QuartzCore
import UserNotifications

final class SampleHandler: RPBroadcastSampleHandler {
    private let encoder = FrameEncoder()
    private let analyzer = Analyzer()
    private let scheduleLock = NSLock()
    private let stopLock = NSLock()
    private let frameLock = NSLock()
    private let stateLock = NSRecursiveLock()
    private var stopTimer: DispatchSourceTimer?
    private var frames: [(time: Double, image: Data)] = []
    private var lastSample = -Double.infinity
    private var nextSend = 0.0
    private var sentFiveSecondNotice = false
    private var paused = false
    private var stopped = false
    private var waitingForBackground = true
    private var waitingForUnlock = false

    override func broadcastStarted(withSetupInfo setupInfo: [String: NSObject]?) {
        ActivityLog.append("EXTENSION_ENTERED", message: "ReplayKit đã gọi BroadcastExtension")
        guard FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: PrototypeConfig.appGroup) != nil,
              let shared = UserDefaults(suiteName: PrototypeConfig.appGroup) else {
            ActivityLog.append("APP_GROUP_ERROR", message: "BroadcastExtension không mở được App Group")
            finishBroadcastWithError(NSError(domain: "ScreenSampler", code: 1,
                userInfo: [NSLocalizedDescriptionKey: "App Group chưa được cấu hình cho Broadcast Extension"]))
            return
        }
        frameLock.lock()
        frames.removeAll()
        frameLock.unlock()
        lastSample = -Double.infinity
        nextSend = 0
        sentFiveSecondNotice = false
        paused = false
        stopped = false
        waitingForBackground = true
        waitingForUnlock = false
        shared.set(false, forKey: "stopRequested")
        shared.set(true, forKey: "broadcastActive")
        shared.removeObject(forKey: "nextAnalysisAt")
        shared.set("Tạm dừng khi app đang mở", forKey: "analysisStatus")
        shared.synchronize()
        AnalysisStatusStore.publish("paused")
        ActivityLog.append("STARTED", message: "Broadcast đã bắt đầu")
        let timer = DispatchSource.makeTimerSource(queue: .main)
        timer.schedule(deadline: .now() + 0.25, repeating: 0.25)
        timer.setEventHandler { [weak self] in self?.checkStopRequested() }
        stopTimer = timer
        timer.resume()
    }

    override func broadcastPaused() {
        stateLock.lock()
        defer { stateLock.unlock() }
        paused = true
        frameLock.lock()
        frames.removeAll()
        frameLock.unlock()
        scheduleLock.lock()
        nextSend = .infinity
        scheduleLock.unlock()
        let shared = UserDefaults(suiteName: PrototypeConfig.appGroup)
        shared?.removeObject(forKey: "nextAnalysisAt")
        shared?.set("Tạm dừng", forKey: "analysisStatus")
        AnalysisStatusStore.publish("paused")
    }
    override func broadcastResumed() {
        stateLock.lock()
        defer { stateLock.unlock() }
        paused = false
        if analyzer.isBusy {
            scheduleLock.lock()
            nextSend = .infinity
            scheduleLock.unlock()
            let shared = UserDefaults(suiteName: PrototypeConfig.appGroup)
            shared?.removeObject(forKey: "nextAnalysisAt")
            if shared?.bool(forKey: "appOpen") != true && shared?.bool(forKey: "deviceLocked") != true {
                let started = shared?.double(forKey: "analysisStartedAt") ?? 0
                AnalysisStatusStore.publish(started > 0 ? "analyzing" : "sending")
            }
        } else {
            scheduleNext()
        }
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
        guard sampleBufferType == .video, !isStopped else { return }
        stateLock.lock()
        defer { stateLock.unlock() }
        guard !paused else { return }
        if UserDefaults(suiteName: PrototypeConfig.appGroup)?.bool(forKey: "stopRequested") == true {
            stopBroadcast(requestedByUser: true)
            return
        }
        let now = CACurrentMediaTime()
        let shared = UserDefaults(suiteName: PrototypeConfig.appGroup)
        shared?.synchronize()
        if shared?.bool(forKey: "deviceLocked") == true {
            if !waitingForUnlock {
                waitingForUnlock = true
                frameLock.lock()
                frames.removeAll()
                frameLock.unlock()
                lastSample = -Double.infinity
                scheduleLock.lock()
                nextSend = .infinity
                scheduleLock.unlock()
                shared?.removeObject(forKey: "nextAnalysisAt")
                shared?.set("Tạm dừng khi màn hình khóa", forKey: "analysisStatus")
                AnalysisStatusStore.publish("paused")
            }
            return
        }
        if waitingForUnlock {
            waitingForUnlock = false
            waitingForBackground = true
        }
        if shared?.bool(forKey: "appOpen") == true {
            if !waitingForBackground {
                waitingForBackground = true
                frameLock.lock()
                frames.removeAll()
                frameLock.unlock()
                lastSample = -Double.infinity
                shared?.removeObject(forKey: "nextAnalysisAt")
                shared?.set("Tạm dừng khi app đang mở", forKey: "analysisStatus")
                AnalysisStatusStore.publish("paused")
            }
            return
        }
        if waitingForBackground {
            waitingForBackground = false
            if analyzer.isBusy {
                scheduleLock.lock()
                nextSend = .infinity
                scheduleLock.unlock()
                shared?.removeObject(forKey: "nextAnalysisAt")
                let started = shared?.double(forKey: "analysisStartedAt") ?? 0
                shared?.set(started > 0 ? "Đang phân tích" : "Đang gửi", forKey: "analysisStatus")
                AnalysisStatusStore.publish(started > 0 ? "analyzing" : "sending")
            } else {
                scheduleNext()
            }
        }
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
        nextSend = .infinity
        scheduleLock.unlock()
        stopLock.lock()
        if !stopped {
            shared?.removeObject(forKey: "nextAnalysisAt")
        }
        let shouldSkip = stopped
        stopLock.unlock()
        guard !shouldSkip else { return }
        guard !analyzer.isBusy else { return }
        frameLock.lock()
        let snapshot = frames.map(\.image)
        frameLock.unlock()
        guard !snapshot.isEmpty else {
            ActivityLog.append("SKIPPED", message: "Bộ đệm trống")
            scheduleNext()
            return
        }
        shared?.set("Đang gửi", forKey: "analysisStatus")
        AnalysisStatusStore.publish("sending")
        analyzer.prepare(snapshot: snapshot) { [weak self] in
            self?.scheduleNext()
        }
    }

    private func scheduleNext() {
        stateLock.lock()
        defer { stateLock.unlock() }
        stopLock.lock()
        let isStopped = stopped
        stopLock.unlock()
        guard !isStopped else { return }
        let shared = UserDefaults(suiteName: PrototypeConfig.appGroup)
        shared?.synchronize()
        if paused || shared?.bool(forKey: "appOpen") == true || shared?.bool(forKey: "deviceLocked") == true {
            scheduleLock.lock()
            nextSend = .infinity
            scheduleLock.unlock()
            shared?.removeObject(forKey: "nextAnalysisAt")
            shared?.set(shared?.bool(forKey: "deviceLocked") == true ? "Tạm dừng khi màn hình khóa" : "Tạm dừng khi app đang mở", forKey: "analysisStatus")
            AnalysisStatusStore.publish("paused")
            return
        }
        let interval = PrototypeConfig.currentSendInterval()
        scheduleLock.lock()
        nextSend = CACurrentMediaTime() + interval
        sentFiveSecondNotice = false
        scheduleLock.unlock()
        shared?.set(Date().addingTimeInterval(interval).timeIntervalSince1970, forKey: "nextAnalysisAt")
        shared?.set("Đang lấy mẫu", forKey: "analysisStatus")
        AnalysisStatusStore.publish("waiting", nextAt: Date().addingTimeInterval(interval))
    }
    private func checkStopRequested() {
        let shared = UserDefaults(suiteName: PrototypeConfig.appGroup)
        shared?.synchronize()
        if shared?.bool(forKey: "stopRequested") == true {
            stopBroadcast(requestedByUser: true)
            return
        }
        stateLock.lock()
        defer { stateLock.unlock() }
        guard !stopped, !paused else { return }
        if shared?.bool(forKey: "deviceLocked") == true {
            if !waitingForUnlock {
                waitingForUnlock = true
                frameLock.lock()
                frames.removeAll()
                frameLock.unlock()
                lastSample = -Double.infinity
                scheduleLock.lock()
                nextSend = .infinity
                scheduleLock.unlock()
                shared?.set("Tạm dừng khi màn hình khóa", forKey: "analysisStatus")
                AnalysisStatusStore.publish("paused")
            }
            return
        }
        if waitingForUnlock {
            waitingForUnlock = false
            waitingForBackground = true
        }
        if shared?.bool(forKey: "appOpen") == true {
            if !waitingForBackground {
                waitingForBackground = true
                frameLock.lock()
                frames.removeAll()
                frameLock.unlock()
                lastSample = -Double.infinity
                scheduleLock.lock()
                nextSend = .infinity
                scheduleLock.unlock()
                shared?.set("Tạm dừng khi app đang mở", forKey: "analysisStatus")
                AnalysisStatusStore.publish("paused")
            }
        } else if waitingForBackground {
            waitingForBackground = false
            ActivityLog.append("RESUMED", message: "App ra nền; bắt đầu chu kỳ mới")
            if analyzer.isBusy {
                scheduleLock.lock()
                nextSend = .infinity
                scheduleLock.unlock()
                let started = shared?.double(forKey: "analysisStartedAt") ?? 0
                shared?.set(started > 0 ? "Đang phân tích" : "Đang gửi", forKey: "analysisStatus")
                AnalysisStatusStore.publish(started > 0 ? "analyzing" : "sending")
            } else {
                scheduleNext()
            }
        }
        notifyFiveSecondsBeforeSend(shared: shared)
    }

    private func notifyFiveSecondsBeforeSend(shared: UserDefaults?) {
        guard shared?.bool(forKey: "appOpen") != true,
              shared?.bool(forKey: "deviceLocked") != true,
              !analyzer.isBusy else { return }
        scheduleLock.lock()
        let remaining = nextSend - CACurrentMediaTime()
        let shouldNotify = !sentFiveSecondNotice && remaining > 0 && remaining <= 5
        if shouldNotify { sentFiveSecondNotice = true }
        scheduleLock.unlock()
        guard shouldNotify else { return }
        let content = UNMutableNotificationContent()
        content.title = "Sắp gửi yêu cầu"
        content.body = "Còn 5 giây nữa sẽ gửi video để phân tích."
        UNUserNotificationCenter.current().add(
            UNNotificationRequest(identifier: "upcoming-\(UUID().uuidString)", content: content, trigger: nil)) { error in
                if let error { ActivityLog.append("ERROR", message: "Thông báo: \(error.localizedDescription)") }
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
        AnalysisStatusStore.publish("stopped")
        if requestedByUser {
            DispatchQueue.main.async { [weak self] in
                self?.finishBroadcastWithError(NSError(domain: "ScreenSampler", code: 0,
                    userInfo: [NSLocalizedDescriptionKey: "Broadcast stopped by user"]))
            }
        }
    }

}
