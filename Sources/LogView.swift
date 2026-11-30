import SwiftUI

struct LogView: View {
    @StateObject private var logStore = LogStore.shared
    var body: some View {
        NavigationView {
            VStack {
                if logStore.lines.isEmpty {
                    Text("暂无日志").foregroundColor(.secondary)
                } else {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 4) {
                            ForEach(logStore.lines, id: \.self) { line in
                                Text(line)
                                    .font(.caption)
                                    .foregroundColor(line.contains("❌") || line.contains("失败") ? .red :
                                                      line.contains("✅") || line.contains("成功") ? .green : .primary)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                            }
                        }
                        .padding()
                    }
                }
            }
            .navigationTitle("日志")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("清空") { logStore.clear() }
                }
            }
        }
    }
}
