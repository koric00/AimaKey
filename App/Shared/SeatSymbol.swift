import SwiftUI
import UIKit

extension Image {
    /// seat.open 同时提供三种尺寸和九档字重，以兼容锁屏的符号渲染。
    /// 小组件和主 App 使用同一个单色符号。若安装包缺少资源，仍能显示系统图标。
    static var openSeatIcon: Image {
        if UIImage(named: "seat.open")?.isSymbolImage == true {
            return Image("seat.open")
        }
        return Image(systemName: "moped.fill")
    }
}
