import SwiftUI
import UIKit

// 点击空白处收起键盘
private func dismissKeyboard() {
    UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder),
                                    to: nil, from: nil, for: nil)
}

// window 级点击识别器：点任意空白收键盘，但不拦截 UIControl（输入框/滑块/按钮照常响应）
private final class KeyboardTapTarget: NSObject {
    static let shared = KeyboardTapTarget()
    @objc func dismiss() { dismissKeyboard() }
}

private final class KeyboardTapDelegate: NSObject, UIGestureRecognizerDelegate {
    static let shared = KeyboardTapDelegate()
    func gestureRecognizer(_ recognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        if let v = touch.view, v is UIControl { return false }
        return true
    }
}

private let kKeyboardTapTag = "settings_keyboard_dismiss"

// 设置页：所有偏移参数一比一可改，改完存本地，不用重新编译
struct SettingsView: View {
    @StateObject private var cfg = AppConfig.shared
    @StateObject private var logStore = LogStore.shared
    @State private var showResetConfirm = false

    var body: some View {
        NavigationView {
            Form {
                Section(header: Text("水印设置")) {
                    TextField("水印文字", text: $cfg.watermarkText)
                    Stepper("字号: \(Int(cfg.watermarkFontSize))", value: $cfg.watermarkFontSize, in: 10...120)
                    HStack {
                        Text("颜色 R"); Slider(value: $cfg.watermarkColorR, in: 0...255); Text("\(Int(cfg.watermarkColorR))")
                    }
                    HStack {
                        Text("颜色 G"); Slider(value: $cfg.watermarkColorG, in: 0...255); Text("\(Int(cfg.watermarkColorG))")
                    }
                    HStack {
                        Text("颜色 B"); Slider(value: $cfg.watermarkColorB, in: 0...255); Text("\(Int(cfg.watermarkColorB))")
                    }
                    HStack {
                        Text("透明度"); Slider(value: $cfg.watermarkColorA, in: 0...255); Text("\(Int(cfg.watermarkColorA))")
                    }
                    Stepper("旋转角度: \(Int(cfg.watermarkAngle))°", value: $cfg.watermarkAngle, in: -90...90)
                    Stepper("横向间距: \(Int(cfg.watermarkSpacingX))", value: $cfg.watermarkSpacingX, in: 100...800)
                    Stepper("纵向间距: \(Int(cfg.watermarkSpacingY))", value: $cfg.watermarkSpacingY, in: 100...800)
                }

                Section(header: Text("截取与涂抹（偏移参数）")) {
                    TextField("目标关键词（逗号分隔）", text: $cfg.targetKeywords)
                    Stepper("顶部留白: \(Int(cfg.paddingTop))", value: $cfg.paddingTop, in: 0...100)
                    Stepper("最大尺寸: \(Int(cfg.maxDim))", value: $cfg.maxDim, in: 1000...6000, step: 100)
                    TextField("字体名（无扩展名）", text: $cfg.fontName)
                    Stepper("涂抹右移: \(Int(cfg.eraseShiftRight))", value: $cfg.eraseShiftRight, in: 0...100)
                    Stepper("右留白: \(Int(cfg.erasePaddingRight))", value: $cfg.erasePaddingRight, in: 0...100)
                    Stepper("上下留白: \(Int(cfg.erasePaddingY))", value: $cfg.erasePaddingY, in: 0...50)
                    HStack {
                        Text("涂抹色 R"); Slider(value: $cfg.eraseFillR, in: 0...255); Text("\(Int(cfg.eraseFillR))")
                    }
                    HStack {
                        Text("涂抹色 G"); Slider(value: $cfg.eraseFillG, in: 0...255); Text("\(Int(cfg.eraseFillG))")
                    }
                    HStack {
                        Text("涂抹色 B"); Slider(value: $cfg.eraseFillB, in: 0...255); Text("\(Int(cfg.eraseFillB))")
                    }
                    TextField("输出目录名", text: $cfg.outputDirName)
                }

                Section(header: Text("业务规则")) {
                    TextEditor(text: $cfg.coreWordsRaw)
                        .frame(height: 180)
                        .font(.caption)
                    TextField("简称映射 全名=>简称,逗号分隔", text: $cfg.shortNamesMapRaw)
                        .font(.caption)
                    TextField("黑名单（逗号分隔）", text: $cfg.blacklistKeywords)
                        .font(.caption)
                }

                Section(header: Text("调试")) {
                    Toggle("调试日志", isOn: $cfg.debugReport)
                    Button("清空日志") { logStore.clear() }
                    Button("恢复默认设置（含所有偏移参数）", role: .destructive) {
                        showResetConfirm = true
                    }
                    .confirmationDialog("确定恢复默认？", isPresented: $showResetConfirm) {
                        Button("恢复默认", role: .destructive) { cfg.resetDefaults() }
                        Button("取消", role: .cancel) {}
                    }
                }

                Section(header: Text("关于")) {
                    Text("所有参数一比一移植自原 Python 脚本。改完立即生效，重启 App 仍在。")
                        .font(.caption).foregroundColor(.secondary)
                }
            }
            .navigationTitle("设置")
            .navigationBarTitleDisplayMode(.inline)
            .contentShape(Rectangle())
            .onTapGesture { dismissKeyboard() }
            .onAppear { installKeyboardTap() }
            .onDisappear { removeKeyboardTap() }
        }
    }

    private func keyWindow() -> UIWindow? {
        if #available(iOS 15.0, *) {
            return UIApplication.shared.connectedScenes
                .compactMap { $0 as? UIWindowScene }
                .flatMap { $0.windows }
                .first { $0.isKeyWindow }
        }
        return UIApplication.shared.windows.first { $0.isKeyWindow }
    }

    private func installKeyboardTap() {
        guard let win = keyWindow() else { return }
        if win.gestureRecognizers?.contains(where: { $0.accessibilityLabel == kKeyboardTapTag }) == true { return }
        let tap = UITapGestureRecognizer(target: KeyboardTapTarget.shared,
                                         action: #selector(KeyboardTapTarget.dismiss))
        tap.cancelsTouchesInView = false
        tap.delegate = KeyboardTapDelegate.shared
        tap.accessibilityLabel = kKeyboardTapTag
        win.addGestureRecognizer(tap)
    }

    private func removeKeyboardTap() {
        guard let win = keyWindow() else { return }
        win.gestureRecognizers?.removeAll { $0.accessibilityLabel == kKeyboardTapTag }
    }
}
