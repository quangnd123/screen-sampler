import SwiftUI
import ReplayKit

struct BroadcastStartButton: UIViewRepresentable {
    func makeUIView(context: Context) -> RPSystemBroadcastPickerView {
        let picker = RPSystemBroadcastPickerView(frame: CGRect(x: 0, y: 0, width: 220, height: 56))
        let extensionURL = Bundle.main.builtInPlugInsURL?.appendingPathComponent("BroadcastExtension.appex")
        picker.preferredExtension = extensionURL.flatMap { Bundle(url: $0)?.bundleIdentifier }
            ?? Bundle.main.bundleIdentifier.map { "\($0).BroadcastExtension" }
        picker.showsMicrophoneButton = false
        picker.tintColor = .white
        picker.backgroundColor = .systemBlue
        picker.layer.cornerRadius = 12
        return picker
    }

    func updateUIView(_ uiView: RPSystemBroadcastPickerView, context: Context) {}
}
