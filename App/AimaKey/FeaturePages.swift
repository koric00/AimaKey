import AimaKit
import SwiftUI

/// 需要已选车辆的页面统一入口。
private struct WithController<Content: View>: View {
    @Environment(AppModel.self) private var model
    @ViewBuilder let content: (VehicleController) -> Content

    var body: some View {
        if let controller = model.currentController {
            content(controller).id(controller.key)
        } else {
            ContentUnavailableView {
                Label("尚未添加车辆钥匙", systemImage: "key.horizontal")
            } description: {
                Text("添加钥匙后即可查看和管理这辆车。")
            } actions: {
                NavigationLink("登录或导入钥匙", value: Route.account)
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                    .tint(Theme.accent)
                    .foregroundStyle(.black)
            }
        }
    }
}

/// 主页、控制页和设置页共用同一个实时状态。
struct PhaseFooter: View {
    let controller: VehicleController
    var subtle = false

    var body: some View {
        HStack(spacing: 8) {
            switch controller.phase {
            case .idle: Label("蓝牙未连接", systemImage: "antenna.radiowaves.left.and.right.slash").foregroundStyle(Theme.secondary)
            case .working(let text):
                ProgressView().controlSize(.small)
                Text(text).foregroundStyle(Theme.secondary)
            case .ready:
                Image(systemName: subtle ? "circle.fill" : "checkmark.circle.fill")
                    .font(subtle ? .system(size: 7) : .footnote)
                    .foregroundStyle(Theme.signal)
                    .accessibilityHidden(true)
                Text("蓝牙已连接").foregroundStyle(subtle ? Theme.secondary : Theme.signal)
            case .failed(let text): Label(text, systemImage: "exclamationmark.triangle.fill").foregroundStyle(.red)
            }
        }
        .font(.footnote)
    }
}

// MARK: - 控制

struct ControlsPage: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let controller = model.currentController
        GeometryReader { geometry in
            let size = geometry.size
            let height = min(size.width * 1.38, max(300, size.height - 200))
            ScrollView {
                VStack(spacing: 0) {
                    if let controller {
                        PhaseFooter(controller: controller)
                    } else {
                        NavigationLink(value: Route.account) {
                            Label("登录或导入钥匙", systemImage: "key.horizontal.fill")
                                .font(.subheadline.weight(.medium))
                                .frame(minHeight: 44)
                        }
                    }

                    // 两个操作锚定到车把和座垫，跟随等比例缩放后的车身。
                    Image("A7Overhead")
                        .resizable()
                        .scaledToFit()
                        .frame(height: height)
                        .shadow(color: .black.opacity(0.38), radius: 14, y: 7)
                        .overlay {
                            GeometryReader { bounds in
                                VehicleButton(controller: controller, action: .find,
                                              icon: Image(systemName: "speaker.wave.2.fill"), title: "寻车", onVehicle: true)
                                    .frame(width: 82)
                                    .position(x: bounds.size.width / 2, y: height * 0.255)
                                VehicleButton(controller: controller, action: .openSeat,
                                              icon: .openSeatIcon, title: "开座桶", onVehicle: true)
                                    .frame(width: 90)
                                    .position(x: bounds.size.width / 2, y: height * 0.72)
                            }
                            .shadow(color: .black, radius: 3, y: 1)
                        }
                        .padding(.vertical, 20)

                    HStack(spacing: 0) {
                        VehicleButton(controller: controller, action: .unlock,
                                      icon: Image(systemName: "lock.open.fill"), title: "解锁", active: controller?.isLocked == false)
                        VehicleButton(controller: controller, action: .lock,
                                      icon: Image(systemName: "lock.fill"), title: "锁车", active: controller?.isLocked == true)
                        VehicleButton(controller: controller, action: .powerOn,
                                      icon: Image(systemName: "bolt.fill"), title: "上电", active: controller?.isPowered == true)
                        VehicleButton(controller: controller, action: .powerOff,
                                      icon: Image(systemName: "power"), title: "下电", active: controller?.isPowered == false)
                    }
                    .padding(.horizontal, 10)
                    Text("锁车后震动会报警，解锁后撤防。上电即可骑行。")
                        .font(.footnote)
                        .foregroundStyle(Theme.secondary)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 24)
                        .padding(.vertical, 20)
                }
                .frame(maxWidth: .infinity)
                .id(controller?.key)
            }
            .scrollIndicators(.hidden)
            .refreshable { await controller?.refresh() }
        }
        .navigationTitle("控制")
    }
}

// MARK: - 车辆设置

struct FeatureGroupPage: View {
    let group: VehicleFeatureGroup

    var body: some View {
        WithController { controller in FeatureGroupContent(group: group, controller: controller) }
            .navigationTitle(group == .security ? "安全" : group.title)
    }
}

private struct FeatureGroupContent: View {
    let group: VehicleFeatureGroup
    let controller: VehicleController

    private var features: [VehicleFeature] { VehicleFeature.allCases.filter { $0.group == group } }

    var body: some View {
        List {
            Section {
                ForEach(features) { feature in
                    FeatureRow(feature: feature, state: controller.features[feature]) { value in
                        Task { await controller.setFeature(feature, value: value) }
                    }
                }
            } footer: {
                VStack(alignment: .leading, spacing: 8) {
                    PhaseFooter(controller: controller)
                    Text("闪电标记表示需要先给车辆上电。功能支持情况以车辆应答为准，无法读取的项目只显示本次设置结果。")
                }
            }
            .listRowBackground(Theme.card)
        }
        .disabled(controller.busy)
        .refreshable { await controller.readFeatures(in: group) }
        .task { await controller.readFeatures(in: group) }
    }
}

private struct FeatureRow: View {
    let feature: VehicleFeature
    let state: FeatureState?
    let set: (Int) -> Void

    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: feature.systemImage)
                .frame(width: 26)
                .foregroundStyle(state.map { $0.value != 0 } == true ? Theme.accent : .secondary)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 4) {
                    Text(feature.title)
                    if feature.requiresPower { Image(systemName: "bolt.fill").font(.caption).foregroundStyle(.yellow).accessibilityLabel("需上电") }
                }
                Text(subtitle).font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            Menu {
                ForEach(feature.choices, id: \.self) { value in
                    Button {
                        set(value)
                    } label: {
                        if state?.value == value { Label(feature.valueTitle(value), systemImage: "checkmark") }
                        else { Text(feature.valueTitle(value)) }
                    }
                }
            } label: {
                HStack(spacing: 4) {
                    Text(state.map { feature.valueTitle($0.value) } ?? "设置")
                    Image(systemName: "chevron.up.chevron.down").font(.caption2)
                }
                .font(.subheadline.weight(.medium))
            }
        }
        .padding(.vertical, 8)
    }

    private var subtitle: String {
        guard let state else { return feature.queryCommand == nil ? "车辆不提供读取" : "未读取" }
        return state.readBack ? "车辆返回" : "车辆已确认设置"
    }
}

// MARK: - NFC

struct NFCPage: View {
    var body: some View {
        WithController { controller in NFCContent(controller: controller) }
            .navigationTitle("NFC 卡片")
    }
}

private struct NFCContent: View {
    let controller: VehicleController
    @State private var deleting: String?

    var body: some View {
        List {
            Section {
                if let nfc = controller.nfc {
                    Toggle(isOn: Binding(get: { nfc.isEnabled }, set: { value in
                        Task { await controller.setNFCEnabled(value) }
                    })) {
                        Label("刷卡解锁", systemImage: "wave.3.right")
                    }
                    if nfc.ids.isEmpty {
                        Text("尚未登记卡片").foregroundStyle(.secondary)
                    }
                    ForEach(Array(nfc.ids.enumerated()), id: \.element) { index, id in
                        HStack {
                            Label("卡片 \(index + 1)", systemImage: "creditcard")
                            Spacer()
                            Text(id).font(.footnote.monospaced()).foregroundStyle(.secondary)
                        }
                        .swipeActions {
                            Button("删除", role: .destructive) { deleting = id }
                        }
                    }
                } else {
                    Text("连接车辆后读取已登记的卡片").foregroundStyle(.secondary)
                }
            } footer: {
                PhaseFooter(controller: controller)
            }
            .listRowBackground(Theme.card)

            Section {
                if controller.nfcLearning {
                    HStack {
                        ProgressView()
                        Text("请把卡片贴近车辆感应区…").padding(.leading, 8)
                        Spacer()
                        Button("停止") { controller.cancelNFCLearning() }
                    }
                } else {
                    Button {
                        Task { await controller.learnNFC() }
                    } label: {
                        Label("添加卡片", systemImage: "plus.circle.fill")
                    }
                    .disabled(controller.busy || controller.nfc == nil || (controller.nfc?.ids.count ?? 0) >= 3)
                }
            } footer: {
                Text(controller.nfcMessage ?? "最多 3 张。添加前请先给车辆上电，点“添加卡片”后 20 秒内把卡片贴近车辆的 NFC 感应区。左滑卡片可删除。")
            }
            .listRowBackground(Theme.card)
        }
        .refreshable { await controller.readNFC() }
        .task { if controller.nfc == nil { await controller.readNFC() } }
        .confirmationDialog("删除这张卡片？", isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }),
                            titleVisibility: .visible, presenting: deleting) { id in
            Button("删除 \(id)", role: .destructive) { Task { await controller.deleteNFC(id) } }
        } message: { _ in
            Text("删除后这张卡片无法再刷卡解锁。")
        }
    }
}

// MARK: - 提示音

struct SoundPage: View {
    var body: some View {
        WithController { controller in SoundContent(controller: controller) }
            .navigationTitle("提示音")
    }
}

private struct SoundContent: View {
    let controller: VehicleController
    @State private var draft: VehicleSoundSettings?

    var body: some View {
        List {
            if let sound = draft ?? controller.sound {
                Section("音量") {
                    if sound.volume != nil {
                        Picker("音量", selection: Binding(get: { draft?.volume ?? sound.volume ?? 0 },
                                                         set: { value in update { $0.volume = value } })) {
                            ForEach(0..<5) { Text("\($0 + 1)").tag($0) }
                        }
                        .pickerStyle(.segmented)
                    } else {
                        Text("这辆车不支持调节音量").foregroundStyle(.secondary)
                    }
                }
                .listRowBackground(Theme.card)
                Section {
                    Stepper("音效 \(sound.effectId)", value: Binding(get: { draft?.effectId ?? sound.effectId },
                                                                    set: { value in update { $0.effectId = value } }), in: 0...30)
                    Button {
                        Task { await controller.playSound(draft?.effectId ?? sound.effectId) }
                    } label: {
                        Label("在车上试听", systemImage: "play.circle.fill")
                    }
                } header: {
                    Text("音效")
                } footer: {
                    Text("不同车型的音效编号不同，可先试听再保存。")
                }
                .listRowBackground(Theme.card)
                Section {
                    Button {
                        guard let draft else { return }
                        Task { await controller.writeSound(draft); self.draft = nil }
                    } label: {
                        Text("保存到车辆").frame(maxWidth: .infinity)
                    }
                    .disabled(draft == nil || draft == controller.sound)
                } footer: {
                    PhaseFooter(controller: controller)
                }
                .listRowBackground(Theme.card)
            } else {
                Section {
                    Text("连接车辆后读取提示音设置").foregroundStyle(.secondary)
                } footer: {
                    PhaseFooter(controller: controller)
                }
                .listRowBackground(Theme.card)
            }
        }
        .disabled(controller.busy)
        .refreshable { draft = nil; await controller.readSound() }
        .task { if controller.sound == nil { await controller.readSound() } }
    }

    private func update(_ change: (inout VehicleSoundSettings) -> Void) {
        guard var current = draft ?? controller.sound else { return }
        change(&current)
        draft = current
    }
}

// MARK: - 记录

struct ActivityPage: View {
    var body: some View {
        WithController { controller in
            List {
                if controller.activity.isEmpty {
                    ContentUnavailableView("还没有操作记录", systemImage: "clock.arrow.circlepath")
                        .listRowBackground(Color.clear)
                }
                ForEach(controller.activity) { entry in
                    VStack(alignment: .leading, spacing: 4) {
                        Text(entry.text).foregroundStyle(entry.isError ? .red : .primary)
                        Text(entry.date, format: .dateTime.month().day().hour().minute().second())
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.secondary)
                    }
                    .listRowBackground(Theme.card)
                }
            }
        }
        .navigationTitle("操作记录")
    }
}
