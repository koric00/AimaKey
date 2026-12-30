# 爱玛电动车协议说明

> 整理自下面几个公开项目，以及为互操作性目的对官方 App 做的分析。非官方文档，可能有误，也可能随官方更新而失效。

## 1. 结论

主要参考 [kenvix/OpenRide](https://github.com/kenvix/OpenRide)：Android 应用，Kotlin 编写，**Apache 2.0** 许可，2026-12-01 有更新。爱玛的**云端账号接口**和**蓝牙控车协议**它都实现了，可以直接移植到 iOS。

| 项目 | 状态 | 用途 |
| --- | --- | --- |
| kenvix/OpenRide | ✅ 可用，最完整 | 爱玛和雅迪的云端登录、钥匙同步、BLE 控车、感应解锁 |
| cbjcllc/aima-mini | ✅ 可用 | 爱玛出行鸿蒙版（ArkTS），可作为第二份参考实现交叉验证 |
| cnMeeko/znddc | ✅ 可用 | 「智能电动车管家」平台（uqbike），不是爱玛官方平台 |

**整体架构**：云端只负责登录和下发蓝牙钥匙，控车全部走本地 BLE。OpenRide 没有远程联网控车和 GPS 轨迹，这两部分见第 7 节。

```
手机号 + 短信验证码 ──► app.aimaiot.cn ──► 车辆列表（含 bluetoothKey / K1 或 K0）
                                                   │
                              iPhone ◄── BLE ──► 车辆中控（解锁/锁车/上下电/寻车/设置）
```

## 2. 云端接口

- **Base URL**：`https://app.aimaiot.cn`
- **方法**：全部是 `POST`，`Content-Type: application/json`
- **公共请求头**：`brandType: 0`、`deviceType`、`platformId`、`currentVersion: 5.9.6`、`model`、`manufacturer`、`sysVersion`、`UUID: ""`；登录后另加 `Authorization: Bearer <accessToken>`
- **响应格式**：`{ code, result, message, data }`。`result == true` 或 `code ∈ {0, 200}` 视为成功；`401` 时用 refreshToken 刷新后重试一次

### 2.1 请求签名

每个请求体都要经过签名处理，实现见 `app/.../AimaCloudSigning.kt`：

1. 把业务字段、`timestamp`（毫秒时间戳字符串）、`nonce`（20 位字母数字随机串）和 `url` 放进同一个字典。`url` 取路径去掉第一段之后的部分，例如 `/user/appUser/sendSmsCode` 对应 `/appUser/sendSmsCode`。
2. 按 key 的字典序排序，拼成 `secret + k1 + v1 + k2 + v2 + … + secret`，跳过对象或数组类型的值，`null` 写作字符串 `"null"`。
3. 对拼接结果做 `SHA-1`，转成大写十六进制，作为 `sign` 字段，和以上所有字段一起放进请求体。
4. `secret` 是 App 内置的常量，见 `AimaCloud.swift` 的 `AimaCloudSigning`。

### 2.2 接口列表

| 路径 | 请求体 | 说明 |
| --- | --- | --- |
| `/user/appUser/sendSmsCode` | `mobile`, `type` (`"2"` 登录 / `"1"` 注册) | 发送验证码，返回 `buttonLockedRemainingSeconds` |
| `/user/appUser/ssoLoginBySms` | `mobile`, `smsCode` | 返回 `accessToken`、`refreshToken`、`userId`、`uuid` |
| `/user/appUser/refreshToken` | `refreshToken` | 刷新令牌 |
| `/user/appUser/registration` | `mobile`, `smsCode`, `password`（大写 MD5） | 注册 |
| `/veh/userVehicleRelation/myVehicleList` | — | **车辆列表**：`id`、`vehicleNick`、`bluetoothMac`、`bluetoothName`、`bluetoothKey`、`uuid`、`cdKey` |
| `/veh/vehicle/checkVehicleCode` | `vehicleCode`（另需请求头 `cdKey`） | 车辆没有 `bluetoothKey` 时查询初始授权，返回 `bluetoothInfo.bluetoothSecretK0` 或 `secretKey` |
| `/veh/vehicle/bindVehicle` | `vehicleCode`, `bluetoothSecretK1`, … | 新车首次绑定（Standard 协议） |
| `/veh/vehicle/getBluetoothSecretkey` + `/veh/vehicle/bind2` | `vinCode` / `vehicleCode` | 新车首次绑定（旧协议） |

**根据钥匙判断协议**：
- `bluetoothKey` 是 32 位十六进制 → Standard 或 Standard 2.1，这个值直接作为 **K1**
- 有 32 字节的 `uuid`，且 `bluetoothKey` 是 16–128 字节文本 → V1、V2 或 V3Bind
- 只有 `cdKey` → 用 `checkVehicleCode` 取 K0，首次 BLE 连接时派生出 K1
- 车辆列表里的 **`evcuType`** 字段直接标明协议代际（来自 aima-mini）：`2` = 原生 V2，`10` = Standard（K1）；`30` 在 OpenRide 中出现于绑定流程，含义未明。其他值两个项目都没覆盖

## 3. BLE 协议：Standard / Standard 2.1（新车型，重点）

实现见 `core/.../AimaStandardProtocol.kt`。

### 3.1 GATT

| 通道 | 特征 UUID | 用途 |
| --- | --- | --- |
| 0 | `00007800-0000-1000-8000-00805f9b34fb` | 认证 |
| 1 | `00007801-…` | 控制 |
| 2 | `00007802-…` | 查询 |
| 4 | `00007804-…`（可选） | 通知 |
| 3 | `7001` 写 / `7002` 通知 | 自定义音效传输 |

通道 0–2 的同一个特征既用来写入，也用来接收通知，所以要订阅 CCCD。OpenRide 会请求 MTU 517，单包长度不能超过 MTU−3。

### 3.2 帧格式

```
明文 body = [cmd][crc8][data...]
    crc8 = 对 [len=data.size+2][cmd][0][data...] 做 CRC16 后取低 8 位
    CRC16：初值 0，多项式 0xA8B3，MSB 优先，不反转
加密   = AES-128-ECB + PKCS7(body, key)        // 认证前 key 为空，不加密
外层帧 = [flags][encLen][encrypted...]
    flags = 0x80 | padding                     // 不加密时为 0
```

- 车辆应答的命令号是**请求命令号 | 0x80**。
- 一帧可能被拆成多个通知分片，需要按 `[1]+2` 计算长度来重组。

### 3.3 认证

**已有 K1（日常使用）**：
1. 在通道 0 写入 `cmd=5`，数据为 `R(16) ‖ SHA256(R ‖ K1)`，不加密。
2. 等待 200 ms，然后在通道 0 用 K1 加密发送 `cmd=3, data=[0]`。应答数据的前 16 字节记为 `C`。
3. `sessionKey = SHA256(K1 ‖ C)[0..16]`，之后所有指令都用 sessionKey 加密。

**只有 K0（首次绑定）**：
1. 在通道 0 发送 `cmd=1`，数据为 `Rp ‖ SHA256(Rp ‖ K0)`。
2. 应答为 `Rb(16) ‖ proof(32)`，需要校验 `proof == SHA256(Rb ‖ K0)`。
3. `K1 = SHA256(Rp ‖ Rb ‖ K0)[0..16]`。
4. 用 K1 加密发送 `cmd=2, data=[0]`，取应答前 16 字节 `C`，`sessionKey = SHA256(K1 ‖ C)[0..16]`。
5. 保存 K1，并调用 `bindVehicle` 回传给云端。
6. 绑定前需要车主物理确认：通道 0 发送 `cmd=6`（2.1 版本为 `cmd=22, [0]`），同时上电并按住刹车。

### 3.4 常用指令

| 动作 | 通道 | cmd | data |
| --- | --- | --- | --- |
| 解锁 / 撤防 | 1 | 1 | `[0]` |
| 锁车 / 设防 | 1 | 1 | `[1]` |
| 上电 / 下电 | 1 | 2 | `[1]` / `[0]` |
| 鸣笛寻车 | 1 | 4 | `[1, 3]` |
| 查询设防状态 | 2 | 8 | — → `[0..3]`，非 0 表示已设防 |
| 查询电源状态 | 2 | 2 | — → `>0` 表示已上电 |
| 电池电压/容量 | 2 | 50 | — |
| NFC 列表 / 学习 | 2:36 / 1:36–39 | | |

- **控制应答**：`data[0] == 0` 表示成功，非 0 是车辆拒绝的状态码。
- **上电特例**：应答为 `1` 表示车辆本来就已上电。
- **确认结果**：OpenRide 发送控制指令后会重新查询状态，最多重试 3 次，状态一致才算操作成功。
- **其他设置**：灯光、能量回收、震动灵敏度等的命令号见 `core/.../VehicleFeatures.kt` 和 `docs/vehicle-driver.md`。

## 4. BLE 协议：V1 / V2 / V3Bind（旧车型）

实现见 `core/.../AimaProtocol.kt`。

- **GATT**：所在服务里 UUID 包含 `adb1` 的特征用于通知，包含 `adb2` 的特征用于写入。
- **认证材料**：用户 `uuid`（32 字节）和 `bluetoothKey`（文本），都来自云端车辆列表。
- **V2 / V3Bind**：
  - 加密：AES-CBC 加 HMAC-SHA256，key、IV 和 MAC key 都是固定常量，见 `AimaV2Codec`。
  - 帧格式：外层帧头 `25 25`，应答帧头 `26 26`。
  - 握手：`kind=1`，`op=2`（V3Bind 为 `op=1`），载荷是 `uuid ‖ bluetoothKey`。
  - 控车：`kind=3, op=1`，载荷为 `时间戳(6) ‖ serial(2) ‖ cmd ‖ on/off`，`cmd ∈ {1,2,3,4,16}`。
- **V1**：
  - 握手：用类似 TLS 1.2 PRF 的方式双向交换随机数（标签 `"adb ble master secret"` / `"adb ble key expansion"`），派生出 6 组会话密钥。
  - 应用帧：AES-CBC 加 HMAC，IV 的前 4 字节是计数器。

本项目只实现了 Standard。

## 5. 移植到 iOS 的注意点

1. **拿不到 MAC 地址**：CoreBluetooth 只提供 `CBPeripheral.identifier`（每台手机各不相同的 UUID），读不到 `bluetoothMac`。
   - 建议的匹配方式：扫描时按服务 `0x7800` 过滤，再用广播名和云端返回的 `bluetoothName` 比对；首次连接成功后，保存 `identifier → 车辆` 的映射。
   - **已实车确认**：广播里有 Manufacturer Data，公司 ID `0x01A8`，24 字节；第 13–18 字节**倒序**就是车辆 MAC（来自 aima-mini 的 `standardAdvertisedMac`）。
     例如倒序后得到 `A1:B2:C3:D4:E5:F6`，广播名就是 `AIMA-D4E5F6`（虚构示例）。
     同一次广播里还有服务 `FF78`和 `1812`（HID，可能用于让手机保持连接、实现感应解锁）。
     → iOS 上可以用广播里的 MAC 与云端返回的 `bluetoothMac` 精确匹配，不必依赖广播名。
2. **没有 Companion Device Manager**：iOS 后台感应解锁可以用 `CBCentralManager` 状态恢复，加上 `bluetooth-central` 后台模式和 `connect(_:options:)` 挂起连接实现。车辆进入范围时系统会唤醒 App，但没法像 Android 那样持续采样 RSSI。
3. **密码学**：
   - SHA-256、HMAC、SHA-1 用 CryptoKit 实现。
   - **AES-ECB / AES-CBC 用 CommonCrypto 的 `CCCrypt` 实现**，CryptoKit 只有 GCM 和 ChaChaPoly。
4. **钥匙存储**：K1、`bluetoothKey` 和 token 存进 Keychain（`kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly`），不要放在 UserDefaults。
5. **快捷指令 / 小组件 / 手表**：可以用 App Intents 做「解锁」「上电」快捷指令。
6. **许可证**：OpenRide 是 Apache 2.0。移植时在 App 里保留版权声明和 LICENSE，并注明做了修改。

## 6. 风险与限制

- **服务端可能变更**：云端接口和签名 secret 来自 App 5.9.6，爱玛升级 App 或服务端后随时可能失效。BLE 协议在车端固件里，相对稳定。
- **用户协议**：使用非官方客户端可能违反爱玛的用户协议，有封号风险。只用于自己的车和账号。
- **行车安全**：OpenRide 的锁车和下电没有车速检查。iOS 版应自己加确认步骤，或者只在车辆静止时才允许下电。
- **实车验证**：兼容性取决于具体模块和固件，需要用自己的车验证。

## 7. 4G 定位与远程接口

以下根据官方 App V6.0.0 分析得出。

**App 结构**：官方 App 是 Flutter 应用，Dart 代码在 `lib/arm64-v8a/libapp.so`。

**主机**：从 `libapp.so` 字符串里得到。
- `https://app.aimaiot.cn`：与登录、车辆列表同一个主机。
- `wss://ws.aimaiot.cn/websocket/`。
- 另外带有 `mqtt_client` 库，有 `mqttAddressHost` 等字段，实时数据可能走 MQTT 推送。

**定位 / 轨迹相关接口**：路径来自字符串。实时 GPS 和轨迹两类接口的参数已确认，见下文。

| 路径 | 推测用途 |
| --- | --- |
| `/veh/vehicle/getRealTimeGPS` | 实时 GPS（已确认，见下） |
| `/veh/vehicle/getRealTimeAddress` | 实时地址 |
| `/veh/vehicle/getRealTimeData` | 实时车况 |
| `/veh/vehicle/drvingTrack` | 骑行轨迹（拼写为原文） |
| `/veh/vehicle/findTrackByTimeArea`、`/veh/vehicle/findTrackExitsTime` | 按时间段查轨迹，以及有轨迹的日期 |
| `/veh/vehicle/statPathDetail` | 行程详情 |
| `/veh/vehicleTrace/setTraceState`、`/veh/vehicleTrace/setBeidouState` | 轨迹记录开关、北斗开关 |

**可能的返回字段名**：`latitude`、`longitude`、`locationTime`、`gpsSignal`、`vehicleGPSSignal`、`vehicleGPRSSignal`、`satellite`、`address`。

**4G 远程控车**：`/veh/vehicleControl/doSend` 和 `/veh/vehicleControl/getResult`。远程设置用 `/veh/vehicleParam/*`。

**实时 GPS**：调用处在 `views/vehicle/home_page/home_location_4g_component/mgr/location_4g_mgr.dart`。
- 请求：`POST https://app.aimaiot.cn/veh/vehicle/getRealTimeGPS`。
- 请求体：`{"vinCode": "<车架号>"}`。在某个车型配置条件下，还会加 `"routeType": "00"`。
- 额外请求头：`vinCode: <车架号>`，通过 `exHeaders` 传入。
- 签名和公共请求头与其他 `/veh/*` 接口相同，都走 `aimaHttp.post`。
- 返回：`data` 被解析成 `VehicleAddressBean`，结构为：
  - `vehicleGps: { lat, lng, timestamp, isInvalid }`
  - `batteryGpsList: [ … ]`：电池自带的定位，元素结构同上。
- 官方 App 把结果缓存进 SQLite 表 `VehicleGps(vinCode, lat, lng, timestamp, address)`，地址另由高德 `regeo` 反查。
- 坐标系：App 用高德地图展示，推测是 GCJ-02。iOS 的 MapKit 在中国大陆同样用 GCJ-02，可以直接显示。

**车架号来源**：`myVehicleList` 每辆车都有 `vinCode` 字段，aima-mini 也用它。

**轨迹**
- `POST /veh/vehicle/findTrackByTimeArea`：请求体 `{vinCode, startDay, endDay}`，请求头带 `vinCode`。
- `POST /veh/vehicle/drvingTrack`：请求体 `{vinCode}`（可能带 `routeType`）；查单次行程时用 `{tripId, type}`。

**4G 远程控车（已实现）**：代码在 `views/vehicle/home_page/vehicle_info_component/vehicle_cmd_sender.dart` 的 `AdbVehicleRemoteCmdSender._adbRealSendRemoteCmd`。
- 选择逻辑（`VehicleCmdSenderWrapper`）：先走蓝牙，失败（"蓝牙未连接/蓝牙控车失败，走远程控车"）再走远程。
  - `evcuType` 为 10、11、30 的是"爱玛蓝牙"车型。这类车如果 `hasBox == 1`（有 4G 盒子），走下面的 `/veh/vehicleControl`；没有 4G 盒子则走 `/business/control/doSend`（本 App 未实现）。
  - 其他车型一律走 `/veh/vehicleControl`。
- 下发：`POST /veh/vehicleControl/doSend`，请求体 `{cmdType, cmdValue, vinCode}`，返回 `data: {serialNo, sendTime}`。
- 指令码（`AdbVehicleCommand` 常量）：

| 动作 | cmdType | cmdValue |
|---|---|---|
| 寻车 | `Find`（id 1） | `"1"` |
| 设防/锁车 | `GuardLock`（id 2） | `"1"` |
| 撤防/解锁 | `GuardLock` | `"0"` |
| 上电 / 下电 | `Power`（id 3） | `"1"` / `"0"` |
| 开座桶 | `SaddleLock`（id 4） | `"1"` |

- 查询结果：每隔 1 秒 `POST /veh/vehicleControl/getResult`，请求体 `{sendTime, serialNo, cmdType, cmdValue, vinCode}`，最多 5 次。
  - `data.result == 1`：成功。
  - 带 `message`，且 `errno` 不为 -1：失败，提示 `message`。
  - 5 次都没有结果：提示"车辆通讯异常，请稍后再试"（500）。
  - 网络异常：提示"网络请求异常"（504）。
- 锁车、上电在查询超时后，官方 App 会再查一次实时车况，确认状态是否已经变化。本 App 未做这一步。

**其他云端接口（已实现）**：都是 `POST`。请求体都带 `vinCode`，请求头也带 `vinCode`。

| 功能 | 接口 | 额外参数 | 返回（data） |
|---|---|---|---|
| 车况 | `/veh/vehicle/getRealTimeData` | — | 一层平铺的对象：`soc`、`leftMileage`、`totalMileage`、`dayMileage`、`speed`、`GuardLock`/`Power`（"1"/"0"）、`gpsSign`、`gprsSign`、`batteryTemp`、`ctrlVoltage`、`soh`、`stboxSoc`、`collectTime`… |
| 车辆详情 | `/veh/vehicle/getVehicleDetail` | `cdKey`（来自车辆列表） | `VehicleDetail`：`isLockPushMsg`、`isPath`、`remaining4GServiceDays`、`trialEndTime`、`saleDate`、`dealerName`、`grantCount`… |
| 锁车后移动报警 | `/veh/vehicleTrace/setLockPushMsg` | `state`：1/0（整数） | — |
| 骑行记录开关 | `/veh/vehicleTrace/setTraceState` | `state`：1/0 | — |
| 总里程 | `/veh/mileageStat/statVinTotal` | — | `totalMileage`、`tripMileage`、`totalRunMinutes`、`totalAvgSpeed`、`totalMaxSpeed`、`tripDays` |
| 最近行程 | `/veh/vehicle/drvingTrack` | 翻页时加 `{tripId, type}` | `TrackInfoBean` 数组：`tripId`、`iccid`、`beginTime`、`endTime`、`mileage`、`avgSpeed`、`maxSpeed`、`diffSeconds`、`start/endAddress`、`start/endLat/Lng` |
| 按日期查行程 | `/veh/vehicle/findTrackByTimeArea` | `startDay`、`endDay`：`yyyyMMdd` | 同上 |
| 有行程的日期 | `/veh/vehicle/findTrackExitsTime` | `month` | 本 App 未用 |
| 单次轨迹 | `/veh/vehicle/statPathDetail` | `{iccid, tripId}`（请求体不带 vinCode，请求头带） | `{gpsList: [{lat, lng, timestamp, direction}], beginTime, endTime}` |
| 电池 | `/veh/userVehicleRelation/checkUserBatteryStatus` | — | `batteryInfo`（JSON 文本：`power`、`voltage`、`temperature`）、`batteryUpdateTime` |
| 共享列表 | `/veh/userVehicleRelation/getGrantListByVinCodeV2` | — | `{familyList, defulatList}`（`defulatList` 是官方原文拼写），每项含 `id`、`userName`、`userMobile`、`permission`、`shareTerminationTime` |
| 添加共享 | `/veh/userVehicleRelation/grant` | `userMobile`、`userName`、`permissions`（"1,2,3,4" 可看骑行记录 / "1,2,4"）、`shareDay`（天数，永久为 null）、`ownerType` | — |
| 删除共享 | `/veh/userVehicleRelation/cancelGrant` | `id` | — |
| 改车辆名称 | `/veh/vehicle/updateVehicleNick` | `vehicleNick`（1~8 个字，不能有表情） | — |

未确认的地方：
- `ownerType` 的取值没查出来，本 App 不传。
- 官方对纯蓝牙车型另有 `_onAddGrantBluetooth` 流程，带 4G 盒子的车走云端。
- 里程单位按公里处理。

**Token 失效与刷新**：官方 `AuthInterceptor.onResponse` 用 `code == 3` 判定 token 失效，不是 401。
- 失效时：如果请求本身就是刷新接口，直接退出登录（"Token失效"）。否则，如果请求头里的 token 已经不是最新的，就换成最新 token 重试；还是同一个 token 则退出登录。
- 官方每次启动都会调用 `/user/appUser/refreshToken` 主动刷新（`LoginService._initRefreshUserToken`）：请求体 `{refreshToken, deviceCode(极光注册 ID)}`，请求头 `Authorization: Bearer <旧 accessToken>`。
- 本 App：收到 `code` 为 3 或 401 时，先刷新一次再重试。同一时间只发一个刷新请求。启动或回到前台时也会主动刷新，两次至少间隔 30 分钟。刷新失败时才要求重新登录。

## 8. 充电判断

- `VehicleBatteryStrategy` 把 `/veh/vehicle/getRealTimeData` 返回的 `batteryWorkMode`（int，缺失按 0）原样存成 `VehicleBatteryModel.chargingMode`。
- 首页电池控件（`vehicle_battery_view.dart`）和车辆预览（`vehicle_preview_vm.dart`）都是 `chargingMode == 1` 时显示充电动画，不看电量变化。4G 服务到期后，还要求蓝牙已连接。
- `VehicleRealDataManager` 的查询间隔：4G 车未连蓝牙 10 秒，已连蓝牙 30 秒；纯蓝牙车 600 / 120 秒。车况超过 60 秒会标记为过期，但充电动画不受影响。
- 蓝牙已连接时，官方改用 7803 特征的仪表上报（`AimaReportInstrument.chargingMode`）。本 App 没有订阅 7803；字节位置推测是第 19 字节，未核实。
- `vehicleBatteryState` 的取值含义仍未查清。

本 App：`VehicleRealtimeStatus.isCharging` 直接用 `batteryWorkMode == 1`，在前台时每 10 秒查一次。只有车辆不返回这个字段时，才退回 `ChargeTracker`（未上电且 40 分钟内电量上涨至少 2 个百分点）。

实车是否上报、插上充电器后多久上报，还没有验证。
