import AppIntents
import SwiftUI
import WidgetKit

@main
struct AimaKeyWidgetBundle: WidgetBundle {
    var body: some Widget {
        VehicleButtonsWidget()
        VehicleStatusWidget()
        UnlockControl()
        PowerOnControl()
        OpenSeatControl()
        LockControl()
        FindControl()
    }
}

// MARK: - 锁屏 / 控制中心 / 操作按钮

/// 控制组件：可放在锁屏底部、控制中心，或绑定到操作按钮。
/// 系统用无参初始化创建控制组件，所以每个动作一个类型，共用 `VehicleControlButton` 的实现。
protocol VehicleControlButton: ControlWidget {
    associatedtype Intent: AppIntent
    static var operation: VehicleActionOption { get }
    static var intent: Intent { get }
    static var title: LocalizedStringResource { get }
}

extension VehicleControlButton {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "com.example.AimaKey.control.\(Self.operation.rawValue)") {
            // 注意：ControlWidgetButton(标题, action:) { … } 的闭包只是“执行中”的标签，
            // 按钮本身只有文字、没有图标，锁屏会显示空白圆圈。必须用 label: 传入带图标的 Label。
            ControlWidgetButton(action: Self.intent) {
                Label {
                    Text(Self.title)
                } icon: {
                    Self.operation.controlIcon
                }
            }
        }
        .displayName(Self.title)
        .description("通过蓝牙对当前选中的车辆执行操作")
    }
}

struct UnlockControl: VehicleControlButton {
    static var intent: UnlockVehicleIntent { UnlockVehicleIntent() }
    static let operation = VehicleActionOption.unlock
    static let title: LocalizedStringResource = "解锁电动车"
}

struct PowerOnControl: VehicleControlButton {
    static var intent: PowerOnVehicleIntent { PowerOnVehicleIntent() }
    static let operation = VehicleActionOption.powerOn
    static let title: LocalizedStringResource = "电动车上电"
}

struct OpenSeatControl: VehicleControlButton {
    static var intent: OpenSeatVehicleIntent { OpenSeatVehicleIntent() }
    static let operation = VehicleActionOption.openSeat
    static let title: LocalizedStringResource = "开座桶"
}

struct LockControl: VehicleControlButton {
    static var intent: LockVehicleIntent { LockVehicleIntent() }
    static let operation = VehicleActionOption.lock
    static let title: LocalizedStringResource = "锁电动车"
}

struct FindControl: VehicleControlButton {
    static var intent: FindVehicleIntent { FindVehicleIntent() }
    static let operation = VehicleActionOption.find
    static let title: LocalizedStringResource = "寻车"
}

// MARK: - 桌面小组件

struct VehicleButtonsEntry: TimelineEntry {
    let date: Date
}

struct VehicleButtonsProvider: TimelineProvider {
    func placeholder(in context: Context) -> VehicleButtonsEntry { VehicleButtonsEntry(date: .now) }
    func getSnapshot(in context: Context, completion: @escaping (VehicleButtonsEntry) -> Void) {
        completion(VehicleButtonsEntry(date: .now))
    }
    func getTimeline(in context: Context, completion: @escaping (Timeline<VehicleButtonsEntry>) -> Void) {
        completion(Timeline(entries: [VehicleButtonsEntry(date: .now)], policy: .never))
    }
}

struct VehicleButtonsWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "com.example.AimaKey.buttons", provider: VehicleButtonsProvider()) { _ in
            VehicleButtonsView()
                .containerBackground(for: .widget) {
                    Color(red: 0.090, green: 0.094, blue: 0.102)
                }
        }
        .configurationDisplayName("爱玛A7pro")
        .description("一键解锁、上电、开座桶、寻车。")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

struct VehicleButtonsView: View {
    @Environment(\.widgetFamily) private var family
    @Environment(\.widgetRenderingMode) private var renderingMode
    @Environment(\.showsWidgetContainerBackground) private var showsBackground

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            if family == .systemSmall {
                Text("爱玛A7pro").font(.caption.weight(.semibold))
                actionRow([.unlock, .powerOn])
                actionRow([.openSeat, .find])
            } else {
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("爱玛A7pro").font(.headline)
                        Text("蓝牙控制").font(.caption).opacity(0.7)
                    }
                    Image("A7HeroWidget")
                        .resizable()
                        .widgetAccentedRenderingMode(.accentedDesaturated)
                        .scaledToFit()
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .accessibilityHidden(true)
                }
                actionRow([.unlock, .powerOn, .openSeat, .find, .lock])
                    .frame(height: 48)
            }
        }
        .foregroundStyle(renderingMode == .fullColor && showsBackground ? Color.white : Color.primary)
        .lineLimit(1)
        .minimumScaleFactor(0.8)
    }

    private func actionRow(_ operations: [VehicleActionOption]) -> some View {
        HStack(spacing: 4) {
            ForEach(operations, id: \.self) { operation in
                actionButton(operation)
            }
        }
    }

    @ViewBuilder
    private func actionButton(_ operation: VehicleActionOption) -> some View {
        switch operation {
        case .unlock: Button(intent: UnlockVehicleIntent()) { buttonLabel(operation) }.buttonStyle(.plain)
        case .lock: Button(intent: LockVehicleIntent()) { buttonLabel(operation) }.buttonStyle(.plain)
        case .powerOn: Button(intent: PowerOnVehicleIntent()) { buttonLabel(operation) }.buttonStyle(.plain)
        case .find: Button(intent: FindVehicleIntent()) { buttonLabel(operation) }.buttonStyle(.plain)
        case .openSeat: Button(intent: OpenSeatVehicleIntent()) { buttonLabel(operation) }.buttonStyle(.plain)
        }
    }

    private func buttonLabel(_ operation: VehicleActionOption) -> some View {
        VStack(spacing: 4) {
            operation.controlIcon
                .font(.system(size: family == .systemSmall ? 17 : 19, weight: .medium))
                .frame(height: 21)
                .accessibilityHidden(true)
            Text(operation.shortTitle).font(.caption2.weight(.medium))
        }
        .opacity(0.86)
        .frame(maxWidth: .infinity, minHeight: 44, maxHeight: .infinity)
        .contentShape(.rect)
    }
}

extension VehicleActionOption {
    var controlIcon: Image {
        switch self {
        case .unlock: Image(systemName: "lock.open.fill")
        case .lock: Image(systemName: "lock.fill")
        case .powerOn: Image(systemName: "bolt.fill")
        case .find: Image(systemName: "speaker.wave.3.fill")
        case .openSeat: .openSeatIcon
        }
    }

    var shortTitle: String {
        switch self {
        case .unlock: "解锁"
        case .lock: "锁车"
        case .powerOn: "上电"
        case .find: "寻车"
        case .openSeat: "座桶"
        }
    }
}
