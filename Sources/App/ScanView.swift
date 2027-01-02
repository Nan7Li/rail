import AVFoundation
import PhotosUI
import SwiftUI

/// Reads a QR code with the camera or from a picture, and hands over what it means.
struct ScanView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    let found: (ScannedCode) -> Void
    private enum Access { case asking, allowed, denied, missing }
    @State private var access = Access.asking
    @State private var picture: PhotosPickerItem?
    @State private var problem: String?
    @State private var done = false

    var body: some View {
        NavigationStack {
            ZStack {
                Color.black.ignoresSafeArea()
                switch access {
                case .asking: ProgressView().tint(.white)
                case .allowed:
                    CameraPreview { take([$0]) }.ignoresSafeArea()
                    RoundedRectangle(cornerRadius: Radius.sheet, style: .continuous).strokeBorder(.white.opacity(0.85), lineWidth: 3).frame(width: 250, height: 250).accessibilityHidden(true)
                case .denied:
                    VStack(spacing: 14) {
                        Text(L("Rail 不能使用相機")).font(.headline)
                        Button(L("打開系統設定")) { if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) } }.buttonStyle(PillStyle(height: 44, wide: false))
                    }
                    .foregroundStyle(.white)
                case .missing: Text(L("這部裝置沒有可用的相機")).foregroundStyle(.white)
                }
            }
            .safeAreaInset(edge: .bottom) {
                VStack(spacing: 14) {
                    Text(problem ?? L("對準節點或訂閱的二維碼")).font(.subheadline).foregroundStyle(.white).multilineTextAlignment(.center)
                        .padding(.horizontal, 14).padding(.vertical, 8).background(.black.opacity(0.55), in: .rect(cornerRadius: Radius.tile, style: .continuous))
                    PhotosPicker(selection: $picture, matching: .images) {
                        Label(L("從相片選擇"), systemImage: "photo").font(.headline).foregroundStyle(Style.text).padding(.horizontal, 22).frame(height: 50).contentShape(.capsule).glass()
                    }
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, 24).padding(.bottom, 20)
            }
            .navigationTitle(L("掃描二維碼")).navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button(L("取消")) { dismiss() } } }
            .toolbarColorScheme(.dark, for: .navigationBar)
        }
        .sensoryFeedback(.success, trigger: done)
        .task {
            guard AVCaptureDevice.default(for: .video) != nil else { access = .missing; return }
            access = await AVCaptureDevice.requestAccess(for: .video) ? .allowed : .denied
        }
        .onChange(of: picture) { _, item in
            guard let item else { return }
            picture = nil
            Task {
                guard let data = try? await item.loadTransferable(type: Data.self) else { problem = L("讀不到這張相片"); return }
                let texts = await Task.detached { ScannedCode.texts(in: data) }.value
                if texts.isEmpty { problem = L("這張相片裡找不到二維碼") } else { take(texts) }
            }
        }
    }

    private func take(_ texts: [String]) {
        guard !done else { return }
        guard let code = ScannedCode.first(of: texts) else { problem = L("這個二維碼不是節點或訂閱"); return }
        done = true
        found(code)
        dismiss()
    }
}

private struct CameraPreview: UIViewRepresentable {
    let read: (String) -> Void
    func makeUIView(context: Context) -> CameraSurface { let view = CameraSurface(); view.reader.read = read; view.start(); return view }
    func updateUIView(_ view: CameraSurface, context: Context) { view.reader.read = read }
    static func dismantleUIView(_ view: CameraSurface, coordinator: ()) { view.reader.stop() }
}

private final class CameraSurface: UIView {
    let reader = CodeReader()
    override class var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }
    func start() {
        guard let layer = layer as? AVCaptureVideoPreviewLayer else { return }
        layer.session = reader.session
        layer.videoGravity = .resizeAspectFill
        reader.start()
    }
}

private final class CodeReader: NSObject, AVCaptureMetadataOutputObjectsDelegate, @unchecked Sendable {
    let session = AVCaptureSession()
    /// Only used on the main thread.
    var read: ((String) -> Void)?
    private let queue = DispatchQueue(label: "rail.camera")

    func start() {
        queue.async { [self] in
            // A camera of several lenses changes to the near one by itself, for small and dense codes.
            let found = AVCaptureDevice.DiscoverySession(deviceTypes: [.builtInTripleCamera, .builtInDualWideCamera, .builtInWideAngleCamera], mediaType: .video, position: .back).devices.first
            guard let camera = found ?? .default(for: .video), let input = try? AVCaptureDeviceInput(device: camera) else { return }
            let output = AVCaptureMetadataOutput()
            session.beginConfiguration()
            // A node with a post-quantum key makes a very dense code.
            if session.canSetSessionPreset(.hd1920x1080) { session.sessionPreset = .hd1920x1080 }
            guard session.canAddInput(input), session.canAddOutput(output) else { session.commitConfiguration(); return }
            session.addInput(input); session.addOutput(output)
            output.setMetadataObjectsDelegate(self, queue: .main)
            if output.availableMetadataObjectTypes.contains(.qr) { output.metadataObjectTypes = [.qr] }
            session.commitConfiguration()
            if let normal = camera.virtualDeviceSwitchOverVideoZoomFactors.first, (try? camera.lockForConfiguration()) != nil {
                camera.videoZoomFactor = CGFloat(truncating: normal); camera.unlockForConfiguration()
            }
            session.startRunning()
        }
    }
    func stop() { queue.async { [self] in if session.isRunning { session.stopRunning() } } }

    func metadataOutput(_ output: AVCaptureMetadataOutput, didOutput objects: [AVMetadataObject], from connection: AVCaptureConnection) {
        if let text = objects.lazy.compactMap({ ($0 as? AVMetadataMachineReadableCodeObject)?.stringValue }).first { read?(text) }
    }
}

extension View {
    /// The scanner, and what follows from a code: a subscription is filled in, nodes are shown before they are added.
    func scanner(_ shown: Binding<Bool>) -> some View { modifier(Scanner(shown: shown)) }
}

private struct Scanner: ViewModifier {
    private struct Links: Identifiable { let id = UUID(); let text: String }
    @Environment(Session.self) private var session
    @Binding var shown: Bool
    @State private var code: ScannedCode?
    @State private var links: Links?
    func body(content: Content) -> some View {
        content
            // The next sheet can only come after this one is gone.
            .sheet(isPresented: $shown, onDismiss: follow) { ScanView { code = $0 } }
            .background { Color.clear.sheet(item: $links) { FoundNodes(text: $0.text) } }
    }
    private func follow() {
        switch code {
        case .subscription(let name, let url): session.tab = .profiles; session.incoming = .init(name: name, url: url)
        case .nodes(let text): links = Links(text: text)
        case nil: break
        }
        code = nil
    }
}

/// Anyone can print a code, so nothing is added before the user has seen it.
private struct FoundNodes: View {
    @Environment(Library.self) private var library
    @Environment(Session.self) private var session
    @Environment(\.dismiss) private var dismiss
    let text: String
    @State private var nodes: [PoolNode]?
    @State private var error: String?
    @State private var busy = false

    var body: some View {
        let replaced = (nodes ?? []).filter { new in library.manualNodes.contains { $0.name == new.name } }.count
        NavigationStack {
            SheetForm {
                Section {
                    ForEach(Array((nodes ?? []).enumerated()), id: \.offset) { _, node in
                        VStack(alignment: .leading, spacing: 3) {
                            Text(node.name).font(.body.weight(.medium)).lineLimit(2)
                            Text("\(node.type) · \(node.address)").font(.caption).foregroundStyle(Style.quiet).lineLimit(1).truncationMode(.middle)
                        }
                    }
                    if nodes == nil, error == nil { ProgressView() }
                } footer: {
                    if let error { Text(error).foregroundStyle(Style.bad) } else if replaced > 0 { Text(L("有 \(replaced) 個同名節點會被取代。")).foregroundStyle(Style.slow) }
                }
                if let nodes, !nodes.isEmpty {
                    Section {
                        Button(L("加入我的節點")) { add(nodes, profile: false) }
                        Button(L("加入並建立配置")) { add(nodes, profile: true) }
                    } footer: { Text(L("要有配置才能連接。只用這些節點的話，選「加入並建立配置」。")) }
                        .disabled(busy)
                }
            }
            .navigationTitle(L("找到的節點")).navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button(L("取消")) { dismiss() } } }
        }
        .presentationDetents([.medium, .large])
        .task { do { nodes = try await library.engine.nodes(in: text) } catch { self.error = error.localizedDescription } }
    }

    private func add(_ nodes: [PoolNode], profile: Bool) {
        busy = true
        Task {
            defer { busy = false }
            do {
                try await library.addNodes(text)
                if profile { try await library.compose(Recipe(items: nodes.map { .init(node: $0, name: $0.name) }), name: nodes.count == 1 ? nodes[0].name : L("我的節點")) }
                dismiss()
                if library.needsApply { await session.apply() }
            } catch { self.error = error.localizedDescription }
        }
    }
}
