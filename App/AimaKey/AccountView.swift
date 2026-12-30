import AimaKit
import SwiftUI
import WidgetKit

struct AccountView: View {
    @Environment(AppModel.self) private var model
    @State private var showImport = false
    @State private var exportText: String?

    var body: some View {
        List {
            if let session = model.session {
                Section("爱玛出行账号") {
                    LabeledContent {
                        Text(masked(session.phone))
                    } label: {
                        Label("手机号", systemImage: "person.crop.circle")
                    }
                    Button {
                        Task { await model.sync() }
                    } label: {
                        HStack {
                            Label("同步车辆与钥匙", systemImage: "arrow.triangle.2.circlepath")
                            if model.isSyncing { Spacer(); ProgressView() }
                        }
                    }
                    .disabled(model.isSyncing)
                    Button("退出登录", role: .destructive) { model.logout() }
                }
                .listRowBackground(Theme.card)
            } else {
                LoginSection()
            }

            if let message = model.message {
                Section { Text(message).foregroundStyle(.secondary) }
                    .listRowBackground(Theme.card)
            }

            if !model.cloudVehicles.isEmpty {
                Section("账号下的车辆") {
                    ForEach(model.cloudVehicles) { vehicle in
                        VStack(alignment: .leading, spacing: 4) {
                            Text(vehicle.name).font(.headline)
                            Text(vehicle.mac ?? "无蓝牙地址").font(.caption.monospaced())
                            Text("协议类型  \(vehicle.evcuType ?? "未返回")").font(.caption).foregroundStyle(Theme.secondary)
                            if let note = vehicle.note {
                                Text(note).font(.caption).foregroundStyle(.orange)
                            } else {
                                Label("已获取 Standard 钥匙", systemImage: "checkmark.circle.fill")
                                    .font(.caption).foregroundStyle(Theme.signal)
                            }
                        }
                        .padding(.vertical, 6)
                    }
                }
                .listRowBackground(Theme.card)
            }

            Section {
                ForEach(model.keys) { key in
                    Button {
                        model.select(key.bluetoothMac)
                    } label: {
                        HStack {
                            VStack(alignment: .leading) {
                                Text(key.name)
                                Text("\(key.protocol.rawValue) · \(key.bluetoothMac)")
                                    .font(.caption.monospaced())
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            if key.bluetoothMac == model.selectedKey?.bluetoothMac {
                                Image(systemName: "checkmark").foregroundStyle(.tint)
                            }
                        }
                    }
                    .foregroundStyle(.primary)
                    .swipeActions {
                        Button("删除", role: .destructive) { model.remove(key) }
                        Button("导出") { exportText = model.exportJSON(key) }.tint(.blue)
                    }
                }
                Button { showImport = true } label: {
                    Label("导入钥匙文件（JSON）", systemImage: "square.and.arrow.down")
                }
            } header: {
                Text("本机钥匙")
            } footer: {
                Text("钥匙保存在本机钥匙串，退出账号后仍可离线控车。导出的文件包含控车凭据，请妥善保管。")
            }
            .listRowBackground(Theme.card)

            LockScreenControlsSection()
        }
        .environment(\.defaultMinListRowHeight, 54)
        .scrollDismissesKeyboard(.interactively)
        .navigationTitle("账号与钥匙")
        .sheet(isPresented: $showImport) { ImportKeyView() }
        .sheet(item: Binding(get: { exportText.map(ExportItem.init) }, set: { exportText = $0?.text })) { item in
            NavigationStack {
                ScrollView { Text(item.text).font(.body.monospaced()).textSelection(.enabled).padding() }
                    .background(Theme.background.ignoresSafeArea())
                    .navigationTitle("导出钥匙")
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar { ShareLink(item: item.text) }
            }
        }
    }

    private func masked(_ phone: String?) -> String {
        guard let phone, phone.count == 11 else { return "已登录" }
        return phone.prefix(3) + "****" + phone.suffix(4)
    }
}

private struct LockScreenControlsSection: View {
    @State private var requested = false

    // 重签工具可能移除扩展。这种情况下刷新模板无法恢复图标。
    private static let hasExtension = Bundle.main.builtInPlugInsURL
        .map { $0.appendingPathComponent("AimaKeyWidgets.appex/Info.plist") }
        .map { FileManager.default.fileExists(atPath: $0.path) } ?? false

    var body: some View {
        Section {
            if Self.hasExtension {
                Button {
                    ControlCenter.shared.reloadAllControls()
                    requested = true
                } label: {
                    Label("刷新锁屏图标", systemImage: "arrow.clockwise")
                }
            } else {
                Label("缺少控制扩展", systemImage: "exclamationmark.triangle")
                    .foregroundStyle(.orange)
            }
        } header: {
            Text("锁屏与控制中心")
        } footer: {
            if !Self.hasExtension {
                Text("请在签名时保留小组件扩展，然后覆盖安装。无需删除 App。")
            } else if requested {
                Text("已请求系统刷新。若图标仍空白，请在锁屏自定界面移除该按钮，再从“爱玛A7pro”添加。")
            }
        }
        .listRowBackground(Theme.card)
    }
}

private struct ExportItem: Identifiable {
    let text: String
    var id: String { text }
}

private struct LoginSection: View {
    @Environment(AppModel.self) private var model
    @State private var phone = ""
    @State private var code = ""
    @State private var countdown = 0
    @State private var working = false
    @State private var error: String?

    var body: some View {
        Section {
            TextField("手机号", text: $phone)
                .keyboardType(.phonePad)
                .textContentType(.telephoneNumber)
            HStack {
                TextField("短信验证码", text: $code)
                    .keyboardType(.numberPad)
                    .textContentType(.oneTimeCode)
                Button(countdown > 0 ? "\(countdown) 秒后重发" : "获取验证码") { Task { await sendCode() } }
                    .buttonStyle(.borderless)
                    .disabled(countdown > 0 || working || normalizedPhone == nil)
            }
            Button {
                Task { await login() }
            } label: {
                HStack {
                    Spacer()
                    Text("登录并同步车辆")
                    if working { ProgressView() }
                    Spacer()
                }
                .font(.headline)
                .foregroundStyle(canLogin ? Color.white : Theme.secondary)
            }
            .listRowBackground(canLogin ? Color(red: 0.20, green: 0.39, blue: 0.82) : Color(white: 0.23))
            .disabled(!canLogin)
            if !phone.isEmpty, normalizedPhone == nil {
                Text("请输入 11 位手机号").foregroundStyle(.secondary).font(.callout)
            }
            if let error { Text(error).foregroundStyle(.red).font(.callout) }
        } header: {
            Text("登录爱玛出行账号")
        } footer: {
            Text("使用爱玛出行的手机号验证码登录，只用于获取你名下车辆的蓝牙钥匙。非官方客户端，可能违反爱玛用户协议。")
        }
        .listRowBackground(Theme.card)
    }

    private var canLogin: Bool {
        !working && normalizedPhone != nil && code.count >= 4
    }

    /// 兼容自动填充/粘贴带来的空格、横线和 +86 前缀。
    private var normalizedPhone: String? {
        var digits = phone.filter { $0.isASCII && $0.isNumber }
        if digits.count == 13, digits.hasPrefix("86") { digits.removeFirst(2) }
        return digits.count == 11 && digits.hasPrefix("1") ? digits : nil
    }

    private func sendCode() async {
        guard let phone = normalizedPhone else { return }
        working = true
        do {
            let seconds = try await model.sendCode(phone: phone)
            error = nil
            working = false
            // 倒计时只锁“获取验证码”，不影响输入验证码和登录。
            countdown = seconds
            while countdown > 0 {
                try? await Task.sleep(for: .seconds(1))
                countdown -= 1
            }
        } catch {
            working = false
            self.error = error.localizedDescription
        }
    }

    private func login() async {
        working = true
        defer { working = false }
        do {
            guard let phone = normalizedPhone else { return }
            try await model.login(phone: phone, code: code.filter { $0.isASCII && $0.isNumber })
            error = nil
        } catch {
            self.error = error.localizedDescription
        }
    }
}

private struct ImportKeyView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""
    @State private var error: String?

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextEditor(text: $text)
                        .font(.body.monospaced())
                        .frame(minHeight: 180)
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.never)
                } footer: {
                    Text(#"兼容 OpenRide 导出格式，例如 {"protocol":"STANDARD","bluetoothMac":"AA:BB:CC:DD:EE:FF","k1":"…32 位十六进制…"}"#)
                }
                .listRowBackground(Theme.card)
                if let error { Text(error).foregroundStyle(.red) }
            }
            .scrollContentBackground(.hidden)
            .background(Theme.background.ignoresSafeArea())
            .navigationTitle("导入钥匙")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("导入") {
                        do {
                            try model.importKey(json: text)
                            dismiss()
                        } catch {
                            self.error = error.localizedDescription
                        }
                    }
                }
            }
        }
    }
}
