import SwiftUI
import UserNotifications

struct ContentView: View {
    let delegate: AppDelegate
    @State private var selectedResult: ResultSelection?
    @State private var showNotificationSettings = false
    @State private var testNotificationStatus: String?
    @State private var captureStartedAt: Date?
    @AppStorage("sendInterval", store: UserDefaults(suiteName: PrototypeConfig.appGroup))
    private var sendInterval = PrototypeConfig.sendInterval
    @State private var intervalInput = ""
    @State private var intervalError = false
    @FocusState private var intervalFocused: Bool

    var body: some View {
        VStack(spacing: 20) {
            Image(systemName: "text.book.closed").font(.system(size: 48))
            Text("Contextual Vocabulary").font(.title.bold())
            VStack(alignment: .leading, spacing: 4) {
                Text("Trước khi dùng, bật 2 mục:").bold()
                Text("1. Settings → Notifications → Screen Sharing → Allow Notifications")
                    .fixedSize(horizontal: false, vertical: true)
                Text("2. Settings → Notifications → ScreenSampler → Allow Notifications và Banners. Nếu có Scheduled Summary, chọn Deliver Immediately.")
                    .fixedSize(horizontal: false, vertical: true)
                Button("Mở thông báo ScreenSampler") {
                    if let url = URL(string: UIApplication.openNotificationSettingsURLString) {
                        UIApplication.shared.open(url)
                    }
                }
            }
            .font(.footnote)
            .frame(maxWidth: .infinity, alignment: .leading)
            .layoutPriority(1)
            VStack(spacing: 6) {
                Text("Start").font(.headline)
                BroadcastStartButton().frame(width: 220, height: 56)
            }
            TimelineView(.periodic(from: .now, by: 1)) { context in
                let shared = UserDefaults(suiteName: PrototypeConfig.appGroup)
                let groupAvailable = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: PrototypeConfig.appGroup) != nil
                let _ = shared?.synchronize()
                let active = shared?.bool(forKey: "broadcastActive") ?? false
                let screenCaptured = UIScreen.main.isCaptured
                let next = shared?.double(forKey: "nextAnalysisAt") ?? 0
                let phase = shared?.string(forKey: "activityPhase") ?? "unsynced"
                let remaining = max(0, Int(ceil(next - context.date.timeIntervalSince1970)))
                let connectionTimedOut = screenCaptured && !active && context.date.timeIntervalSince(captureStartedAt ?? context.date) >= 10
                VStack {
                    Text(groupAvailable ? (active ? (phase == "sending" ? "Đang gửi" : phase == "analyzing" ? "Đang phân tích" : next > 0 ? "Gửi request sau \(remaining) giây" : phase == "paused" ? "Tạm dừng khi app đang mở" : "Chưa đồng bộ") : (connectionTimedOut ? "Không kết nối được broadcast" : (screenCaptured ? "Đang kết nối broadcast..." : "Chưa bắt đầu broadcast"))) : "App Group chưa được cấu hình")
                        .font(.headline)
                    Text(groupAvailable ? (connectionTimedOut ? "Dừng chia sẻ rồi bấm Start lại." : (shared?.string(forKey: "analysisStatus") ?? "Nhấn nút trên để bắt đầu")) : "Kiểm tra App Group trong Signing & Capabilities của app và Broadcast Extension")
                        .font(.footnote).foregroundStyle(.secondary)
                }
            }
            HStack {
                Text("Gửi mỗi")
                TextField("Giây", text: $intervalInput)
                    .keyboardType(.numberPad)
                    .textFieldStyle(.roundedBorder)
                    .focused($intervalFocused)
                    .frame(width: 72)
                Text("giây")
                Button("Lưu") {
                    if let value = Int(intervalInput), (10...120).contains(value) {
                        sendInterval = Double(value)
                        intervalInput = String(value)
                        intervalError = false
                        intervalFocused = false
                    } else {
                        intervalError = true
                    }
                }
            }
            if intervalError {
                Text("Nhập số nguyên từ 10 đến 120 giây.")
                    .font(.footnote).foregroundStyle(.red)
            }
            Button("Thử banner") {
                testNotificationStatus = "Đang gửi thông báo thử..."
                let content = UNMutableNotificationContent()
                content.title = "ScreenSampler"
                content.body = "Kiểm tra banner"
                content.sound = .default
                UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: "test-\(UUID())", content: content, trigger: nil)) { error in
                    ActivityLog.append(error == nil ? "TEST_NOTIFICATION_SENT" : "ERROR",
                                       message: error?.localizedDescription ?? "Đã gửi thông báo thử")
                    DispatchQueue.main.async {
                        testNotificationStatus = error.map { "Không gửi được: \($0.localizedDescription)" }
                            ?? "Đã chuyển thông báo cho iOS. Nếu không thấy banner, đóng bảng Chia sẻ màn hình rồi kiểm tra Trung tâm thông báo và cài đặt Banner."
                    }
                }
            }
            .buttonStyle(.bordered)
            if let testNotificationStatus {
                Text(testNotificationStatus).font(.footnote).foregroundStyle(.secondary)
            }
            TimelineView(.periodic(from: .now, by: 1)) { _ in
                VStack(alignment: .leading) {
                    HStack {
                        Text("Nhật ký").font(.headline)
                        Spacer()
                        Button("Xóa") { ActivityLog.clear() }
                    }
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 8) {
                            ForEach(ActivityLog.entries()) { entry in
                                Button {
                                    if entry.event == "FOUND", let id = entry.requestID {
                                        selectedResult = ResultSelection(id: id)
                                    }
                                } label: {
                                    HStack(alignment: .top) {
                                        Text(entry.date, format: .dateTime.hour().minute().second())
                                        Text(entry.event).bold()
                                        Text(entry.message)
                                        if entry.event == "FOUND" { Image(systemName: "chevron.right") }
                                    }
                                    .font(.caption).frame(maxWidth: .infinity, alignment: .leading)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }
            }
        }
        .padding()
        .background {
            Color(uiColor: .systemBackground)
                .onTapGesture { intervalFocused = false }
        }
        .onAppear {
            sendInterval = PrototypeConfig.currentSendInterval()
            intervalInput = String(Int(sendInterval))
            captureStartedAt = UIScreen.main.isCaptured ? .now : nil
            let center = UNUserNotificationCenter.current()
            center.getNotificationSettings { settings in
                if settings.authorizationStatus == .notDetermined {
                    center.requestAuthorization(options: [.alert, .badge, .sound]) { granted, error in
                        if let error { ActivityLog.append("ERROR", message: "Quyền thông báo: \(error.localizedDescription)") }
                        else if !granted { ActivityLog.append("NOTIFICATIONS_OFF", message: "Bật thông báo cho ScreenSampler trong Cài đặt iPhone") }
                    }
                } else if settings.authorizationStatus != .authorized || settings.alertSetting != .enabled || settings.alertStyle == .none || settings.scheduledDeliverySetting == .enabled {
                    DispatchQueue.main.async { showNotificationSettings = true }
                }
            }
            delegate.onSelect = { id in selectedResult = ResultSelection(id: id) }
            if let id = delegate.selectedRequestID { selectedResult = ResultSelection(id: id) }
        }
        .onReceive(NotificationCenter.default.publisher(for: UIScreen.capturedDidChangeNotification)) { _ in
            captureStartedAt = UIScreen.main.isCaptured ? .now : nil
        }
        .sheet(item: $selectedResult) { selection in
            ResultDetail(requestID: selection.id)
        }
        .alert("Bật thông báo", isPresented: $showNotificationSettings) {
            Button("Mở Cài đặt") {
                UIApplication.shared.open(URL(string: UIApplication.openNotificationSettingsURLString)!)
            }
            Button("Để sau", role: .cancel) {}
        } message: {
            Text("Cho phép thông báo và bật Banner. Nếu ScreenSampler nằm trong Tóm tắt theo lịch, hãy chuyển sang Gửi ngay.")
        }
    }
}

private struct ResultSelection: Identifiable {
    let id: String
}

private struct ResultDetail: View {
    let requestID: String
    @State private var loaded: (StoredResult, Data)?
    @State private var markingLearned = false
    @State private var learningError: String?

    var body: some View {
        ScrollView {
            if let loaded, let image = UIImage(data: loaded.1) {
                VStack(alignment: .leading, spacing: 16) {
                    Text(loaded.0.word).font(.largeTitle.bold())
                    Text(loaded.0.semanticCoreVI ?? loaded.0.meaning).font(.title2.bold())
                    if let lemma = loaded.0.lemma, lemma.caseInsensitiveCompare(loaded.0.word) != .orderedSame {
                        Text("Từ gốc: \(lemma)").font(.subheadline).foregroundStyle(.secondary)
                    }
                    if let english = loaded.0.semanticCore {
                        Text(english).font(.body).foregroundStyle(.secondary)
                    }
                    if let example = loaded.0.example {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Ví dụ").font(.caption).foregroundStyle(.secondary)
                            Text(example)
                        }
                    }
                    Image(uiImage: image).resizable().scaledToFit()
                    if loaded.0.level != nil || loaded.0.pagerankRank != nil {
                        VStack(alignment: .leading, spacing: 4) {
                            if let level = loaded.0.level {
                                Text("Level: \(level)")
                            }
                            if let rank = loaded.0.pagerankRank, let total = loaded.0.rankTotal {
                                Text("Thứ hạng PageRank: \(rank) / \(total) nhóm nghĩa")
                            }
                        }
                        .font(.footnote).foregroundStyle(.secondary)
                    }
                    if loaded.0.learnedAt != nil {
                        Label("Đã học", systemImage: "checkmark.circle.fill")
                            .foregroundStyle(.green)
                    } else if let groupID = loaded.0.senseGroupID {
                        Button {
                            markLearned(loaded.0, groupID: groupID)
                        } label: {
                            if markingLearned { ProgressView() }
                            else { Text("Đánh dấu đã học") }
                        }
                        .buttonStyle(.borderedProminent)
                        .disabled(markingLearned)
                        if let learningError {
                            Text(learningError).font(.footnote).foregroundStyle(.red)
                        }
                    }
                }.padding()
            } else {
                Text("Không tìm thấy kết quả hoặc ảnh đã bị xóa").padding()
            }
        }
        .background(Color(uiColor: .systemBackground))
        .onAppear { loaded = ResultStore.load(requestID) }
    }

    private func markLearned(_ result: StoredResult, groupID: String) {
        markingLearned = true
        learningError = nil
        var request = URLRequest(url: PrototypeConfig.backendURL.deletingLastPathComponent()
            .appendingPathComponent("progress").appendingPathComponent(groupID))
        request.httpMethod = "PUT"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = Data("{\"learned\":true}".utf8)
        URLSession.shared.dataTask(with: request) { _, response, error in
            DispatchQueue.main.async {
                markingLearned = false
                if let error {
                    learningError = "Không kết nối được máy chủ: \(error.localizedDescription)"
                } else if (response as? HTTPURLResponse)?.statusCode == 409 {
                    learningError = "Chế độ dữ liệu mẫu không lưu trạng thái đã học."
                } else if (response as? HTTPURLResponse)?.statusCode != 200 {
                    learningError = "Chưa thể đánh dấu đã học. Hãy thử lại."
                } else if ResultStore.markLearned(result) {
                    loaded = ResultStore.load(requestID)
                } else {
                    learningError = "Đã lưu trên máy chủ nhưng không lưu được trên iPhone."
                }
            }
        }.resume()
    }
}
