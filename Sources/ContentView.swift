import SwiftUI
import PhotosUI
import Photos
import UIKit

struct ContentView: View {
    @StateObject private var cfg = AppConfig.shared
    @StateObject private var logStore = LogStore.shared
    @State private var showPicker = false
    @State private var pickedImages: [UIImage] = []
    @State private var isProcessing = false
    @State private var progressText = ""
    @State private var results: [ProcessResult] = []
    @State private var showToast = ""
    @State private var previewImage: UIImage? = nil

    var body: some View {
        NavigationView {
            VStack(spacing: 16) {
                // 顶部说明
                VStack(spacing: 6) {
                    Image(systemName: "photo.on.rectangle.angled")
                        .font(.system(size: 40))
                        .foregroundColor(.blue)
                    Text("选择美团团购截图，自动识别并生成套餐图")
                        .font(.subheadline).foregroundColor(.secondary)
                    Text("结果自动存入相册，套餐文本复制到剪贴板")
                        .font(.caption).foregroundColor(.secondary)
                }
                .padding(.top, 12)

                // 选图按钮（PHPicker，兼容 iOS 15）
                Button(action: { showPicker = true }) {
                    HStack {
                        Image(systemName: "plus.circle.fill")
                        Text(pickedImages.isEmpty ? "选择截图（可多选）" : "重新选择（已选 \(pickedImages.count) 张）")
                            .fontWeight(.semibold)
                    }
                    .frame(maxWidth: .infinity)
                    .padding()
                    .background(Color.blue)
                    .foregroundColor(.white)
                    .cornerRadius(12)
                }
                .padding(.horizontal)
                .sheet(isPresented: $showPicker) {
                    ImagePicker(images: $pickedImages)
                }

                // 处理按钮
                Button(action: { runProcess() }) {
                    HStack {
                        if isProcessing {
                            ProgressView().progressViewStyle(.circular).frame(width: 18, height: 18)
                        } else {
                            Image(systemName: "wand.and.stars")
                        }
                        Text(isProcessing ? "处理中…" : "开始处理")
                            .fontWeight(.semibold)
                    }
                    .frame(maxWidth: .infinity)
                    .padding()
                    .background(pickedImages.isEmpty || isProcessing ? Color.gray : Color.green)
                    .foregroundColor(.white)
                    .cornerRadius(12)
                }
                .disabled(pickedImages.isEmpty || isProcessing)
                .padding(.horizontal)

                if !progressText.isEmpty {
                    Text(progressText)
                        .font(.caption).foregroundColor(.secondary)
                        .padding(.horizontal)
                }

                // 结果预览（横向滚动）
                if !results.isEmpty {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 12) {
                            ForEach(Array(results.enumerated()), id: \.offset) { _, r in
                                VStack {
                                    Image(uiImage: r.image)
                                        .resizable()
                                        .scaledToFit()
                                        .frame(width: 110, height: 160)
                                        .cornerRadius(8)
                                        .onTapGesture { previewImage = r.image }
                                    Text(r.fname)
                                        .font(.caption2)
                                        .lineLimit(2)
                                        .frame(width: 110)
                                }
                            }
                        }
                        .padding(.horizontal)
                    }
                    Text("共成功 \(results.count) 张，已存入相册")
                        .font(.caption).foregroundColor(.green)
                }

                Spacer()

                // 最近日志
                VStack(alignment: .leading, spacing: 2) {
                    ForEach(logStore.lines.suffix(3), id: \.self) { line in
                        Text(line).font(.caption2).foregroundColor(.secondary).lineLimit(1)
                    }
                }
                .padding(.horizontal)
                .frame(maxWidth: .infinity, minHeight: 50, alignment: .topLeading)
            }
            .navigationTitle("图片处理")
            .navigationBarTitleDisplayMode(.inline)
            .overlay(alignment: .bottom) {
                if !showToast.isEmpty {
                    Text(showToast)
                        .padding()
                        .background(Color.black.opacity(0.8))
                        .foregroundColor(.white)
                        .cornerRadius(10)
                        .padding(.bottom, 20)
                        .onAppear {
                            DispatchQueue.main.asyncAfter(deadline: .now()+2) { showToast = "" }
                        }
                }
            }
            .sheet(item: Binding(get: {
                previewImage.map { PreviewItem(image: $0) }
            }, set: { _ in previewImage = nil })) { item in
                PreviewView(image: item.image)
            }
        }
    }

    private func runProcess() {
        isProcessing = true
        results = []
        logStore.log("==== 开始处理 \(pickedImages.count) 张 ====")

        var successes: [ProcessResult] = []
        for (i, img) in pickedImages.enumerated() {
            progressText = "处理第 \(i+1)/\(pickedImages.count) 张…"
            if let r = ImageProcessor.shared.processOneImage(img, originName: "img_\(i+1)") {
                successes.append(r)
            }
        }

        guard !successes.isEmpty else {
            isProcessing = false
            progressText = ""
            showToast = "没有成功处理的图片，去看看日志"
            return
        }

        successes.sort { (Double($0.amount) ?? 9999) < (Double($1.amount) ?? 9999) }
        var clipLines: [String] = []
        let group = DispatchGroup()
        for r in successes {
            group.enter()
            saveToPhotoLibrary(r.image) { _ in group.leave() }
            clipLines.append("\(r.amount) 吃\(r.package)\n")
        }
        UIPasteboard.general.string = clipLines.joined()
        logStore.log("文本列表已复制到剪贴板")

        results = successes
        progressText = ""
        isProcessing = false
        showToast = "完成！共 \(successes.count) 张"
    }

    private func saveToPhotoLibrary(_ image: UIImage, completion: @escaping (Bool) -> Void) {
        PHPhotoLibrary.shared().performChanges({
            PHAssetChangeRequest.creationRequestForAsset(from: image)
        }) { success, _ in
            DispatchQueue.main.async {
                if success { LogStore.shared.log("相册已存入一张 ✓") }
                completion(success)
            }
        }
    }
}

// ============================================================
//  PHPickerViewController 包装（支持多选，兼容 iOS 15）
// ============================================================
struct ImagePicker: UIViewControllerRepresentable {
    @Binding var images: [UIImage]
    @Environment(\.presentationMode) var presentationMode

    func makeUIViewController(context: Context) -> PHPickerViewController {
        var config = PHPickerConfiguration()
        config.filter = .images
        config.selectionLimit = 0   // 0 = 不限制，多选
        let picker = PHPickerViewController(configuration: config)
        picker.delegate = context.coordinator
        return picker
    }
    func updateUIViewController(_ uiViewController: PHPickerViewController, context: Context) {}
    func makeCoordinator() -> Coordinator { Coordinator(self) }

    class Coordinator: NSObject, PHPickerViewControllerDelegate {
        let parent: ImagePicker
        init(_ parent: ImagePicker) { self.parent = parent }
        func picker(_ picker: PHPickerViewController, didFinishPicking results: [PHPickerResult]) {
            picker.dismiss(animated: true)
            guard !results.isEmpty else { return }
            var loaded: [UIImage] = []
            let group = DispatchGroup()
            for r in results {
                if r.itemProvider.canLoadObject(ofClass: UIImage.self) {
                    group.enter()
                    r.itemProvider.loadObject(ofClass: UIImage.self) { obj, _ in
                        if let img = obj as? UIImage { loaded.append(img) }
                        group.leave()
                    }
                }
            }
            group.notify(queue: .main) {
                self.parent.images = loaded
            }
        }
    }
}

struct PreviewItem: Identifiable {
    let id = UUID()
    let image: UIImage
}

struct PreviewView: View {
    let image: UIImage
    @Environment(\.dismiss) var dismiss
    var body: some View {
        NavigationView {
            Image(uiImage: image).resizable().scaledToFit().padding()
                .navigationTitle("预览").navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .navigationBarTrailing) {
                        Button("完成") { dismiss() }
                    }
                }
        }
    }
}
