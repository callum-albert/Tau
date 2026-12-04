import SwiftUI

struct ExtensionDialogSheet: View {
    let request: ExtensionUIRequest
    let onSubmit: (_ value: String?, _ confirmed: Bool?, _ cancelled: Bool) -> Void

    @State private var inputText: String = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 8) {
                Image(systemName: "puzzlepiece.extension.fill")
                    .foregroundStyle(TauTheme.Colors.accent)
                Text(request.title ?? "扩展请求")
                    .font(.system(size: 15, weight: .semibold))
                Spacer()
            }

            if let msg = request.message, !msg.isEmpty {
                Text(msg)
                    .font(.system(size: 13))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            switch request.method {
            case "select":
                VStack(spacing: 6) {
                    ForEach(request.options ?? [], id: \.self) { option in
                        Button {
                            onSubmit(option, nil, false)
                        } label: {
                            HStack {
                                Text(option)
                                    .font(.system(size: 13))
                                Spacer()
                                Image(systemName: "chevron.right")
                                    .font(.system(size: 11))
                                    .foregroundStyle(.secondary)
                            }
                            .padding(.horizontal, 12)
                            .padding(.vertical, 9)
                            .background(TauTheme.Colors.subtleSurface)
                            .clipShape(RoundedRectangle(cornerRadius: 8))
                        }
                        .buttonStyle(.plain)
                    }
                }

                HStack {
                    Spacer()
                    Button("取消") {
                        onSubmit(nil, nil, true)
                    }
                    .keyboardShortcut(.cancelAction)
                }

            case "confirm":
                HStack {
                    Spacer()
                    Button("取消") {
                        onSubmit(nil, false, true)
                    }
                    .keyboardShortcut(.cancelAction)
                    Button("拒绝") {
                        onSubmit(nil, false, false)
                    }
                    Button("确认") {
                        onSubmit(nil, true, false)
                    }
                    .buttonStyle(.borderedProminent)
                    .keyboardShortcut(.defaultAction)
                }

            case "input":
                TextField(request.placeholder ?? "请输入...", text: $inputText)
                    .textFieldStyle(.roundedBorder)
                HStack {
                    Spacer()
                    Button("取消") {
                        onSubmit(nil, nil, true)
                    }
                    .keyboardShortcut(.cancelAction)
                    Button("确定") {
                        onSubmit(inputText, nil, false)
                    }
                    .buttonStyle(.borderedProminent)
                    .keyboardShortcut(.defaultAction)
                }

            case "editor":
                TextEditor(text: $inputText)
                    .font(.system(size: 13, design: .monospaced))
                    .frame(minHeight: 180)
                    .padding(6)
                    .background(TauTheme.Colors.subtleSurface)
                    .clipShape(RoundedRectangle(cornerRadius: 8))
                    .onAppear {
                        inputText = request.prefill ?? ""
                    }
                HStack {
                    Spacer()
                    Button("取消") {
                        onSubmit(nil, nil, true)
                    }
                    .keyboardShortcut(.cancelAction)
                    Button("提交") {
                        onSubmit(inputText, nil, false)
                    }
                    .buttonStyle(.borderedProminent)
                }

            default:
                Button("关闭") {
                    onSubmit(nil, nil, true)
                }
            }
        }
        .padding(20)
        .frame(width: 440)
    }
}
