# AimaKey

爱玛电动车的**非官方** iOS 客户端，以 A7 Pro 为原型。用自己的爱玛出行账号同步车辆钥匙，之后直接用蓝牙控车；带 4G 模块的车还能远程控车、看位置和车况。

> 本项目与爱玛科技没有任何关系，未获其授权或认可。使用非官方客户端可能违反爱玛的用户协议，有封号风险。只用于你自己的车和账号，风险自负。

## 界面

<p align="center">
  <img src="docs/images/charging.png" alt="横屏：正在充电" width="100%">
</p>
<p align="center">
  <img src="docs/images/home.png" alt="竖屏首页" width="32%">
  <img src="docs/images/status.png" alt="车况页" width="32%">
</p>

iPhone Duo 的内屏和外屏：

<p align="center">
  <img src="docs/images/duo-open.png" alt="iPhone Duo 内屏" width="62%">
  <img src="docs/images/duo-cover.png" alt="iPhone Duo 外屏" width="30%">
</p>

截图来自模拟器，车辆和数据都是虚构的演示内容。

## 功能

- 蓝牙控车：解锁、锁车、上电、下电、寻车、开座桶。蓝牙失败时可改走 4G 远程
- 可拖动、缩放的三维车模，车况变化会反映在画面上，充电时显示充电枪特效
- 车况、电池、车辆位置、骑行轨迹、钥匙共享、NFC、灯光等车辆设置
- Siri、快捷指令、锁屏和控制中心按钮、桌面小组件
- 适配横屏、灵动岛和 iPhone Duo 的内外屏

## 要求

- iOS 18 以上。锁屏、控制中心和桌面按钮需要 iOS 27，更早的系统上请用 Siri 或快捷指令
- 车辆需使用 Standard 协议（蓝牙特征 `7800/7801/7802`）。旧款 V1/V2 模块，以及只有 K0、需要首次配对的车辆不支持

## 安装

到 [Releases](https://github.com/koric00/AimaKey/releases/latest) 下载 `AimaKey-*-unsigned.ipa`。这个包**没有签名**，不能直接点开安装，要先用下面任意一种方法签名。

### 方法一：爱思助手（用自己的 Apple ID，需要电脑）

1. 电脑上打开爱思助手，用数据线连接 iPhone。
2. 进入「工具箱 → IPA 签名」，添加下载的 IPA。
3. 选择用 Apple ID 签名，登录后勾选账号和 IPA，点「开始签名」。中途可能要输入双重认证验证码。
4. 签名完成后，把已签名的 IPA 安装到手机。
5. 第一次打开前，到手机的「设置 → 通用 → VPN 与设备管理」里信任这个 Apple ID。如果系统要求，再打开「设置 → 隐私与安全性 → 开发者模式」。

免费 Apple ID 的签名 **7 天后过期**。过期后重新签名，覆盖安装即可，不要先删除 App，否则要重新登录。建议用一个单独的 Apple ID 来签名。

不同版本的按钮名称可能略有差别，可以参考[爱思助手官方教程](https://www.i4.cn/news_detail_38195.html)。

### 方法二：全能签（用自己的证书，手机上完成）

1. 准备好自己的证书：`.p12`、它的密码，和包含你这台设备的 `.mobileprovision`。
2. 在全能签里导入证书，确认状态有效。
3. 导入下载的 IPA，点它选择签名。
4. 把 **BundleId 改成证书绑定的 App ID**，再签名、安装。通配符证书可以自己取一个。

BundleId 和证书对不上时，App 可能照样能打开，但锁屏和控制中心的按钮会空白，桌面小组件会加不上或崩溃。

> 证书和密码等于你的签名身份，不要发给别人，也不要贴到 issue 里。

### 方法三：用 Xcode 自己编译

1. 用 Xcode 27 打开 `App/AimaKey.xcodeproj`。
2. 给 **AimaKey** 和 **AimaKeyWidgets** 两个 target 选择你自己的 Team。
3. 把 Bundle Identifier 从 `com.example.aimakey` 改成你自己的。小组件的必须是它后面加 `.Widgets`。
4. 连接 iPhone 运行。

### 小组件显示未登录

“车辆状态”小组件要读取 App 存在钥匙串里的登录信息，需要 App 和小组件有相同的钥匙串权限。用 Xcode 编译时，给两个 target 都加上 Keychain Sharing，并设同一个组。用工具签名时，取决于工具和证书。读不到也不影响其他功能。

## 使用

第一次打开时允许蓝牙权限。

1. 「账号与钥匙」里用爱玛出行的手机号和验证码登录，会自动同步车辆和蓝牙钥匙。也可以导入 OpenRide 格式的钥匙 JSON。
2. 靠近车辆后会自动连接。连接前请彻底关闭官方 App，否则车辆可能被它占用。
3. 云端功能需要车架号。同步不到时，App 会提示手动填写。

所有快捷入口都不提供「下电」，避免骑行中误触。

## 隐私

- 登录令牌、蓝牙钥匙和车架号只存在本机钥匙串，标记为仅限本设备，不会随 iCloud 同步。
- App 只连接爱玛的服务器，没有统计，也没有第三方 SDK。地图由系统的 MapKit 提供。
- 提 issue 时，**不要贴出**手机号、token、蓝牙钥匙（K0/K1）、车架号、MAC 地址或导出的钥匙 JSON。拿到钥匙的人可以开走你的车。

## 目录

| 路径 | 内容 |
| --- | --- |
| `AimaKit/` | 纯 Swift 协议包：帧编解码、蓝牙认证、云端客户端，附单元测试 |
| `App/AimaKey/` | App 主体（SwiftUI、SceneKit、CoreBluetooth） |
| `App/Widgets/` | 锁屏、控制中心和桌面小组件 |
| `App/Shared/` | App 与小组件共用的代码 |
| `docs/protocol.md` | 协议说明 |

## 开发

```bash
cd AimaKit && swift test
```

没有车也能看界面：Debug 版加启动参数 `-demoCloud` 使用虚构的云端数据，再加 `-demoCharging` 演示充电过程。

## 已知限制

- 充电状态的判断方法与官方 App 一致，但还没有在实车上确认上报速度。
- 云端请求沿用爱玛出行 5.9.6 的参数，爱玛升级接口后可能失效。已同步到本机的蓝牙钥匙不受影响。
- 退到后台会断开蓝牙，没有感应解锁。

## 致谢与许可

协议实现移植自 [kenvix/OpenRide](https://github.com/kenvix/OpenRide)（Apache-2.0），并参考了 [cbjcllc/aima-mini](https://github.com/cbjcllc/aima-mini)。车辆图片由图像生成工具制作，三维车模由代码生成。

本项目以 [Apache License 2.0](LICENSE) 发布，见 [NOTICE](NOTICE)。
