import SwiftUI
import UserNotifications

struct ContentView: View {
    let delegate: AppDelegate
    @State private var selectedID: String?
    @State private var showingDetail = false

    var body: some View {
        VStack(spacing: 20) {
            Image(systemName: "text.book.closed").font(.system(size: 48))
            Text("Contextual Vocabulary").font(.title.bold())
            Text("Nhấn Start, xác nhận chia sẻ màn hình, rồi chuyển sang ứng dụng khác.")
                .multilineTextAlignment(.center).foregroundStyle(.secondary)
            VStack(spacing: 6) {
                Text("Start").font(.headline)
                BroadcastStartButton().frame(width: 220, height: 56)
            }
            TimelineView(.periodic(from: .now, by: 1)) { context in
                let shared = UserDefaults(suiteName: PrototypeConfig.appGroup)
                let groupAvailable = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: PrototypeConfig.appGroup) != nil
                let _ = shared?.synchronize()
                let active = shared?.bool(forKey: "broadcastActive") ?? false
                let next = shared?.double(forKey: "nextAnalysisAt") ?? 0
                let remaining = max(0, Int(ceil(next - context.date.timeIntervalSince1970)))
                VStack {
                    Text(groupAvailable ? (active ? "Gửi request sau \(remaining) giây" : "Chưa bắt đầu broadcast") : "App Group chưa được cấu hình")
                        .font(.headline)
                    Text(groupAvailable ? (shared?.string(forKey: "analysisStatus") ?? "Nhấn nút trên để bắt đầu") : "Kiểm tra App Group trong Signing & Capabilities của app và Broadcast Extension")
                        .font(.footnote).foregroundStyle(.secondary)
                }
            }
            Button("Stop") {
                let shared = UserDefaults(suiteName: PrototypeConfig.appGroup)
                shared?.set(true, forKey: "stopRequested")
                shared?.removeObject(forKey: "nextAnalysisAt")
            }
                .buttonStyle(.bordered)
            Text("Gửi video từ \(Int(PrototypeConfig.bufferSeconds)) giây gần nhất mỗi \(Int(PrototypeConfig.sendInterval)) giây.")
                .font(.footnote).foregroundStyle(.secondary)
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
                                        selectedID = id; showingDetail = true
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
        .onAppear {
            UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .badge, .sound]) { _, _ in }
            delegate.onSelect = { id in selectedID = id; showingDetail = true }
            if let id = delegate.selectedRequestID { selectedID = id; showingDetail = true }
        }
        .sheet(isPresented: $showingDetail) {
            if let id = selectedID { ResultDetail(requestID: id) }
        }
    }
}

private struct ResultDetail: View {
    let requestID: String
    @State private var loaded: (StoredResult, Data)?

    var body: some View {
        ScrollView {
            if let loaded, let image = UIImage(data: loaded.1) {
                VStack(alignment: .leading, spacing: 16) {
                    Text(loaded.0.word).font(.largeTitle.bold())
                    Text(loaded.0.meaning).font(.title3)
                    Image(uiImage: image).resizable().scaledToFit()
                }.padding()
            } else {
                Text("Kết quả đã bị xóa").padding()
            }
        }
        .onAppear { loaded = ResultStore.load(requestID) }
    }
}
