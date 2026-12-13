import Foundation
import UserNotifications
import QuartzCore

private struct AnalyzeResponse: Decodable {
    let request_id: String
    let status: String
    let word: String?
    let dictionary_meaning: String?
    let timestamp: Double?
    let sense_idx: Int?
    let sense_group_id: String?
    let lemma: String?
    let semantic_core: String?
    let semantic_core_vi: String?
    let example: String?
    let level: Int?
    let pagerank_rank: Int?
    let rank_total: Int?
    let message: String?
}

final class Analyzer {
    private let lock = NSLock()
    private var busy = false
    private var stopped = false
    private var activeID: String?
    private var snapshot: [Data] = []
    private var videoURL: URL?
    private var task: URLSessionDataTask?
    private var timer: DispatchSourceTimer?
    private var uploadStarted = 0.0
    private var completed: (() -> Void)?
    private let session: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForResource = PrototypeConfig.clientDeadline
        config.timeoutIntervalForRequest = PrototypeConfig.clientDeadline
        return URLSession(configuration: config)
    }()

    var isBusy: Bool { lock.lock(); defer { lock.unlock() }; return busy }

    func stop() {
        lock.lock()
        stopped = true
        let id = activeID
        if let id { finishLocked(id: id, event: "STOPPED", message: "Broadcast đã dừng") }
        else { ActivityLog.append("STOPPED", message: "Broadcast đã dừng") }
        lock.unlock()
    }

    func prepare(snapshot frames: [Data], completed: @escaping () -> Void) {
        lock.lock()
        guard !busy, !stopped else { lock.unlock(); return }
        busy = true
        self.completed = completed
        let id = UUID().uuidString
        activeID = id
        snapshot = frames
        lock.unlock()
        VideoRecorder.makeVideo(from: frames) { [weak self] url in
            guard let self else { if let url { try? FileManager.default.removeItem(at: url) }; return }
            self.lock.lock()
            guard self.activeID == id, !self.stopped else {
                self.lock.unlock()
                if let url { try? FileManager.default.removeItem(at: url) }
                return
            }
            guard let url else {
                self.finishLocked(id: id, event: "SKIPPED", message: "Không dựng được MP4")
                self.lock.unlock()
                return
            }
            self.videoURL = url
            let shared = UserDefaults(suiteName: PrototypeConfig.appGroup)
            shared?.synchronize()
            guard shared?.bool(forKey: "appOpen") != true,
                  shared?.bool(forKey: "deviceLocked") != true else {
                self.finishLocked(id: id, event: "SKIPPED", message: "App đang mở hoặc màn hình khóa")
                self.lock.unlock()
                return
            }
            guard let video = try? Data(contentsOf: url) else {
                self.finishLocked(id: id, event: "SKIPPED", message: "Không đọc được MP4")
                self.lock.unlock()
                return
            }
            let boundary = "Boundary-\(id)"
            var body = Data()
            func append(_ text: String) { body.append(Data(text.utf8)) }
            append("--\(boundary)\r\nContent-Disposition: form-data; name=\"request_id\"\r\n\r\n\(id)\r\n")
            append("--\(boundary)\r\nContent-Disposition: form-data; name=\"video\"; filename=\"screen.mp4\"\r\nContent-Type: video/mp4\r\n\r\n")
            body.append(video)
            append("\r\n--\(boundary)--\r\n")
            var request = URLRequest(url: PrototypeConfig.backendURL)
            request.httpMethod = "POST"
            request.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")
            request.httpBody = body
            shared?.synchronize()
            guard shared?.bool(forKey: "appOpen") != true,
                  shared?.bool(forKey: "deviceLocked") != true else {
                self.finishLocked(id: id, event: "SKIPPED", message: "App đang mở hoặc màn hình khóa")
                self.lock.unlock()
                return
            }
            let newTask = self.session.dataTask(with: request) { [weak self] data, response, error in
                self?.handle(id: id, data: data, response: response, error: error)
            }
            self.task = newTask
            self.uploadStarted = CACurrentMediaTime()
            shared?.set(Date().timeIntervalSince1970, forKey: "analysisStartedAt")
            let deadline = DispatchSource.makeTimerSource(queue: .global())
            deadline.schedule(deadline: .now() + PrototypeConfig.clientDeadline)
            deadline.setEventHandler { [weak self] in self?.timeout(id: id) }
            self.timer = deadline
            deadline.resume()
            ActivityLog.append("SENT", requestID: id, message: "Đã gửi MP4")
            if shared?.bool(forKey: "appOpen") != true && shared?.bool(forKey: "deviceLocked") != true {
                self.setStatus("Đang phân tích")
                AnalysisStatusStore.publish("analyzing")
            }
            newTask.resume()
            self.notifyProgress(id: id)
            self.lock.unlock()
        }
    }

    private func timeout(id: String) {
        lock.lock()
        if activeID == id { finishLocked(id: id, event: "CLIENT_TIMEOUT", message: "Quá \(Int(PrototypeConfig.clientDeadline)) giây") }
        lock.unlock()
    }

    private func handle(id: String, data: Data?, response: URLResponse?, error: Error?) {
        lock.lock()
        defer { lock.unlock() }
        guard activeID == id, !stopped else { return }
        if CACurrentMediaTime() - uploadStarted >= PrototypeConfig.clientDeadline {
            finishLocked(id: id, event: "CLIENT_TIMEOUT", message: "Response đến muộn")
            return
        }
        if let error {
            finishLocked(id: id, event: "NETWORK_ERROR", message: error.localizedDescription)
            return
        }
        guard let http = response as? HTTPURLResponse, http.statusCode == 200 else {
            finishLocked(id: id, event: "ERROR", message: "HTTP \((response as? HTTPURLResponse)?.statusCode ?? -1)")
            return
        }
        guard let data, let result = try? JSONDecoder().decode(AnalyzeResponse.self, from: data) else {
            finishLocked(id: id, event: "ERROR", message: "Response không hợp lệ")
            return
        }
        guard result.request_id == id else { return }
        switch result.status {
        case "FOUND":
            guard let timestamp = result.timestamp, timestamp.isFinite, timestamp >= 0,
                  let word = result.word, !word.isEmpty,
                  let meaning = result.dictionary_meaning, !meaning.isEmpty,
                  !snapshot.isEmpty else {
                finishLocked(id: id, event: "ERROR", message: "FOUND thiếu dữ liệu")
                return
            }
            let position = timestamp * Double(PrototypeConfig.videoFPS)
            let index = position >= Double(snapshot.count - 1) ? snapshot.count - 1 : max(0, Int(position.rounded()))
            let stored = StoredResult(requestID: id, word: word, senseIndex: result.sense_idx ?? 0,
                                      meaning: meaning, createdAt: Date(), senseGroupID: result.sense_group_id,
                                      learnedAt: nil, lemma: result.lemma,
                                      semanticCore: result.semantic_core, semanticCoreVI: result.semantic_core_vi,
                                      example: result.example, level: result.level,
                                      pagerankRank: result.pagerank_rank, rankTotal: result.rank_total)
            guard ResultStore.save(stored, image: snapshot[index]) else {
                finishLocked(id: id, event: "ERROR", message: "Không lưu được kết quả")
                return
            }
            if stopped || UserDefaults(suiteName: PrototypeConfig.appGroup)?.bool(forKey: "stopRequested") == true {
                finishLocked(id: id, event: "STOPPED", message: "Broadcast đã dừng")
                return
            }
            let content = UNMutableNotificationContent()
            content.title = word
            content.body = meaning
            content.sound = .default
            content.userInfo = ["request_id": id]
            let notificationCenter = UNUserNotificationCenter.current()
            notificationCenter.getNotificationSettings { settings in
                if settings.authorizationStatus != .authorized || settings.alertSetting != .enabled || settings.alertStyle == .none {
                    ActivityLog.append("NOTIFICATIONS_OFF", requestID: id, message: "Bật Banner cho ScreenSampler trong Cài đặt iPhone")
                } else if settings.scheduledDeliverySetting == .enabled {
                    ActivityLog.append("NOTIFICATIONS_DELAYED", requestID: id, message: "ScreenSampler đang nằm trong Tóm tắt theo lịch; chuyển sang Gửi ngay trong Cài đặt iPhone")
                }
            }
            notificationCenter.add(UNNotificationRequest(identifier: id, content: content, trigger: nil)) { error in
                if let error { ActivityLog.append("ERROR", requestID: id, message: error.localizedDescription) }
                else { ActivityLog.append("NOTIFICATION_SENT", requestID: id, message: "Đã chuyển thông báo cho iOS") }
            }
            finishLocked(id: id, event: "FOUND", message: "\(word) — \(meaning)")
        case "NONE", "ERROR", "LLM_TIMEOUT":
            finishLocked(id: id, event: result.status, message: result.message ?? "")
        default:
            finishLocked(id: id, event: "ERROR", message: "Status không hợp lệ")
        }
    }

    private func finishLocked(id: String, event: String, message: String) {
        task?.cancel()
        timer?.cancel()
        timer = nil
        task = nil
        if let videoURL { try? FileManager.default.removeItem(at: videoURL) }
        videoURL = nil
        snapshot.removeAll()
        activeID = nil
        busy = false
        UserDefaults(suiteName: PrototypeConfig.appGroup)?.removeObject(forKey: "analysisStartedAt")
        let completion = completed
        completed = nil
        ActivityLog.append(event, requestID: id, message: message)
        setStatus("\(event): \(message)")
        if ["NONE", "ERROR", "LLM_TIMEOUT", "NETWORK_ERROR", "CLIENT_TIMEOUT"].contains(event) {
            notifyOutcome(event: event)
        }
        if let completion { DispatchQueue.main.async(execute: completion) }
    }

    private func notifyOutcome(event: String) {
        let content = UNMutableNotificationContent()
        content.title = event == "NONE" ? "Chưa tìm ra từ" : "Không thể phân tích"
        switch event {
        case "NONE": content.body = "Sẽ thử lại ở lượt tiếp theo."
        case "CLIENT_TIMEOUT", "LLM_TIMEOUT": content.body = "Quá thời gian chờ. Sẽ thử lại ở lượt tiếp theo."
        case "NETWORK_ERROR": content.body = "Không kết nối được máy chủ."
        default: content.body = "Có lỗi xảy ra. Xem nhật ký trong app."
        }
        content.sound = .default
        UNUserNotificationCenter.current().add(
            UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil)) { error in
                if let error { ActivityLog.append("ERROR", message: "Thông báo: \(error.localizedDescription)") }
        }
    }

    private func notifyProgress(id: String) {
        let content = UNMutableNotificationContent()
        content.title = "Đã gửi yêu cầu"
        content.body = "Đang phân tích..."
        UNUserNotificationCenter.current().add(
            UNNotificationRequest(identifier: "processing-\(id)", content: content, trigger: nil)) { error in
                if let error { ActivityLog.append("ERROR", requestID: id, message: "Thông báo: \(error.localizedDescription)") }
        }
    }

    private func setStatus(_ status: String) {
        UserDefaults(suiteName: PrototypeConfig.appGroup)?.set(status, forKey: "analysisStatus")
    }
}
