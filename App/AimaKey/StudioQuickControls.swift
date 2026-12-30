import AimaKit
import SwiftUI

struct StudioQuickControls: View {
    let controller: VehicleController?
    let compact: Bool
    let orbit: A7Orbit
    @AppStorage("studio.quickControlOrder") private var savedOrder = ""
    @State private var customizing = false

    private enum Shortcut: String, CaseIterable {
        case lock, find, power, seat

        var title: String {
            switch self {
            case .lock: "解锁与锁车"
            case .find: "寻车"
            case .power: "上电与下电"
            case .seat: "开座桶"
            }
        }

        var icon: Image {
            switch self {
            case .lock: Image(systemName: "lock.fill")
            case .find: Image(systemName: "speaker.wave.2.fill")
            case .power: Image(systemName: "power")
            case .seat: .openSeatIcon
            }
        }
    }

    private var order: [Shortcut] {
        let items = savedOrder.split(separator: ",").compactMap { Shortcut(rawValue: String($0)) }
        guard items.count == Shortcut.allCases.count, Set(items).count == items.count else {
            return Shortcut.allCases
        }
        return items
    }

    var body: some View {
        VStack(spacing: compact ? 0 : 28) {
            HStack(spacing: 0) {
                ForEach(order, id: \.self) { shortcut in
                    vehicleButton(shortcut).frame(maxWidth: .infinity)
                }
            }
            .frame(height: 58)

            HStack(spacing: compact ? 10 : 16) {
                utilityButton("自定义控制") { customizing = true }
                utilityButton("切换视角", icon: "rotate.3d") {
                    orbit.go(to: orbit.preview.facesRear ? A7Pose() : .rear)
                }
                .accessibilityValue(orbit.pose.facesRear ? "车尾视角" : "车头视角")
                utilityButton("复位", icon: "arrow.counterclockwise") { orbit.go(to: A7Pose()) }
                    .disabled(orbit.pose.isHome && !orbit.moving)
                    .opacity(orbit.pose.isHome && !orbit.moving ? 0.54 : 1)
            }
        }
        .sheet(isPresented: $customizing) { editor }
    }

    private func vehicleButton(_ item: Shortcut) -> VehicleButton {
        switch item {
        case .lock:
            let locked = controller?.isLocked != false
            return VehicleButton(controller: controller, action: locked ? .unlock : .lock,
                                 icon: locked ? item.icon : Image(systemName: "lock.open.fill"),
                                 title: locked ? "解锁" : "锁车")
        case .power:
            let powered = controller?.isPowered == true
            return VehicleButton(controller: controller, action: powered ? .powerOff : .powerOn,
                                 icon: item.icon, title: powered ? "下电" : "上电")
        case .find, .seat:
            return VehicleButton(controller: controller, action: item == .find ? .find : .openSeat,
                                 icon: item.icon, title: item.title)
        }
    }

    private func utilityButton(_ title: String, icon: String? = nil, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Text(title)
                if let icon { Image(systemName: icon).accessibilityHidden(true) }
            }
            .font(.system(size: 12, weight: .medium))
            .lineLimit(1)
            .minimumScaleFactor(0.85)
            .foregroundStyle(Color(white: 0.54))
            .padding(.horizontal, compact ? 10 : 13)
            .frame(height: 34)
            .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(.white.opacity(0.22), lineWidth: 1))
            .frame(height: 44)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
    }

    private var editor: some View {
        NavigationStack {
            List {
                Section("拖动右侧把手调整顺序") {
                    ForEach(order, id: \.self) { item in
                        Label { Text(item.title) } icon: { item.icon }
                    }
                    .onMove { offsets, destination in
                        var items = order
                        items.move(fromOffsets: offsets, toOffset: destination)
                        savedOrder = items.map(\.rawValue).joined(separator: ",")
                    }
                }
                Button("恢复默认顺序") { savedOrder = "" }
                    .disabled(order == Shortcut.allCases)
            }
            .environment(\.editMode, .constant(.active))
            .navigationTitle("自定义控制")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { customizing = false }
                }
            }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }
}
