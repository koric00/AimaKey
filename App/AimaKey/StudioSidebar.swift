import SwiftUI

/// 左侧始终保留车辆选择和菜单。右侧使用原有的导航目的地。
struct StudioSidebar: View {
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let controller: VehicleController?
    @Binding var path: [Route]
    let compact: Bool
    @State private var expanded = false
    @ScaledMetric(relativeTo: .title2) private var titleSize: CGFloat = 24
    @ScaledMetric(relativeTo: .title3) private var labelSize: CGFloat = 21

    private var selected: Route { path.last ?? .controls }
    private var inset: CGFloat { compact ? 12 : 20 }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                heading
                    .padding(.horizontal, inset)
                    .padding(.top, compact ? 9 : 31)
                    .padding(.bottom, compact ? 14 : 28)

                if expanded, let controller {
                    statusCard(controller)
                        .padding(.bottom, 18)
                        .transition(.opacity)
                }
                ForEach(menuItems) { item in
                    row(item)
                }
            }
            .padding(.horizontal, inset)
            .padding(.bottom, 24)
        }
        .scrollIndicators(.hidden)
        .refreshable { await controller?.refresh() }
        .onChange(of: controller?.key) { expanded = false }
    }

    private var heading: some View {
        VStack(alignment: .leading, spacing: 1) {
            Menu {
                if !model.keys.isEmpty {
                    Picker("选择车辆", selection: Binding(
                        get: { model.selectedKey?.bluetoothMac ?? "" }, set: { model.select($0) }
                    )) {
                        ForEach(model.keys) { key in Text(key.name).tag(key.bluetoothMac) }
                    }
                    Divider()
                }
                Button("账号与钥匙", systemImage: "key.horizontal") { path = [.account] }
            } label: {
                HStack(spacing: 8) {
                    Text(model.selectedKey?.name ?? "爱玛 A7 Pro")
                        .font(compact ? .title3.bold() : .system(size: titleSize, weight: .semibold))
                        .multilineTextAlignment(.leading)
                        .lineLimit(2)
                        .minimumScaleFactor(0.8)
                    Image(systemName: "chevron.down")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(Color(white: 0.52))
                }
                .frame(minHeight: 44, alignment: .leading)
                .foregroundStyle(.white)
                .contentShape(Rectangle())
            }

            if let controller {
                Button {
                    withAnimation(reduceMotion ? nil : .snappy(duration: 0.24)) { expanded.toggle() }
                } label: {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack(spacing: 9) {
                            Image(systemName: controller.isPowered == true ? "bolt.fill" : "power")
                            Text(controller.isPowered.map { $0 ? "已上电" : "未上电" } ?? "电源未知")
                            Text("·")
                            Text(controller.isLocked.map { $0 ? "已锁车" : "已解锁" } ?? "车锁未知")
                        }
                        .foregroundStyle(controller.isPowered == true ? Theme.signal : Color(white: 0.6))
                        .font(.subheadline.bold())
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                        PhaseFooter(controller: controller, subtle: true)
                            .multilineTextAlignment(.leading)
                    }
                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityHint(expanded ? "收起车辆详情" : "展开车辆详情")
            } else {
                Button { path = [.account] } label: {
                    Label("登录或导入钥匙", systemImage: "key.horizontal.fill")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(Theme.secondary)
                        .frame(minHeight: 44)
                }
                .buttonStyle(.plain)
            }
        }
    }

    private func statusCard(_ controller: VehicleController) -> some View {
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("最近操作").font(.subheadline.bold())
                    Spacer()
                    if let entry = controller.activity.first {
                        Text(entry.date, style: .time).font(.footnote).foregroundStyle(Theme.secondary)
                    }
                }
                Text(controller.activity.first?.text ?? "暂无操作记录")
                    .font(.subheadline)
                    .foregroundStyle(Theme.secondary)
            }
            .padding(18)

            Divider()
            HStack(spacing: 0) {
                Button("刷新状态") { Task { await controller.refresh() } }
                    .frame(maxWidth: .infinity)
                    .disabled(controller.busy)
                Divider()
                Button("操作记录") { path = [.activity] }
                    .frame(maxWidth: .infinity)
            }
            .font(.footnote.weight(.medium))
            .foregroundStyle(Color(white: 0.76))
            .frame(height: 46)
        }
        .background(Theme.card, in: RoundedRectangle(cornerRadius: 11))
    }

    private func row(_ item: MenuItem) -> some View {
        let active = selected == item.route
        return Button {
            if item.route == .controls {
                path = path.isEmpty ? [.controls] : []
            } else {
                path = [item.route]
            }
        } label: {
            HStack(spacing: compact ? 12 : 16) {
                Image(systemName: item.systemImage)
                    .font(.system(size: item.route == .controls ? 15 : 19, weight: .medium))
                    .foregroundStyle(active ? .white : Color(white: 0.55))
                    .frame(width: 23)
                VStack(alignment: .leading, spacing: 5) {
                    Text(item.title)
                        .font(compact ? .body.weight(.semibold) : .system(size: labelSize, weight: .semibold))
                    if let subtitle = item.subtitle {
                        Text(subtitle).font(compact ? .footnote : .subheadline.weight(.medium))
                            .foregroundStyle(Color(white: 0.57))
                    }
                }
                .multilineTextAlignment(.leading)
                Spacer(minLength: 0)
            }
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity, minHeight: compact ? 49 : 60, alignment: .leading)
            .padding(.vertical, item.subtitle == nil ? 0 : (compact ? 6 : 10))
            .padding(.horizontal, compact ? 12 : 25)
            .background(.white.opacity(active ? 0.042 : 0), in: RoundedRectangle(cornerRadius: 11))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(active ? .isSelected : [])
        .padding(.bottom, compact ? 3 : 5)
    }
}
