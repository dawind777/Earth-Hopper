# Earth Hopper

Earth Hopper 是一款 macOS 定位测试工具，可在地图上选点，并通过 Xcode 的 devicectl 将开发者模拟位置发送到已配对的 iPhone 或 iPad。

## 功能

- 采用 Liquid Glass 悬浮玻璃界面设计（macOS 26+ 使用原生 `.glassEffect` / `GlassEffectContainer`，macOS 14+ 自动兼容回退）
- 在 Apple 地图上点击选点，或在底部悬浮玻璃控制栏输入经纬度并一键定位视野
- 自动检测通过 USB 连接且已配对的 iPhone 和 iPad，顶部 HUD 实时显示设备连接状态
- 支持 Xcode 已配对设备通过 Wi-Fi 连接
- 连接设备时自动准备 Xcode 开发者服务
- 支持将中国大陆地图常用的 GCJ-02 坐标转换为 WGS-84
- 一键应用模拟位置或恢复定位，操作进度直接融合在主按钮中，命令结果以可展开的悬浮提示条展示

## 系统要求

- macOS 14 或更新版本
- 安装 Xcode，并可使用 xcrun devicectl
- iPhone 或 iPad 已信任这台 Mac、与 Xcode 配对并启用开发者模式
- 无线使用时，Mac 和设备连接同一 Wi-Fi 网络，且网络允许 IPv6 设备通信

## 使用方法

打开 outputs/Earth Hopper.app，通过 USB 连接已配对的设备，在地图上选择位置，然后点击“应用模拟位置”。要恢复真实定位，点击“恢复真实定位”。

首次使用无线连接时，先用 USB 将设备与 Xcode 配对。在 Device Hub 中确认设备可用后，Mac 和设备连接同一 Wi-Fi 网络，再拔掉数据线。工具会从 Xcode 设备列表发现无线连接的设备，并在列表中标出连接方式。

同时连接多台设备时，可从设备列表选择目标设备。坐标转换开关默认开启，适用于从中国大陆地图拾取的 GCJ-02 坐标。输入 WGS-84 坐标时，请关闭转换。

## 编译源码

    xcrun swiftc -Xfrontend -disable-sandbox -parse-as-library -module-cache-path /private/tmp/earth-hopper-module-cache -target arm64-apple-macos14.0 work/LocationApp.swift -o /private/tmp/EarthHopper

编译产物是 macOS 可执行文件。已打包的应用位于 outputs/Earth Hopper.app。

## 定位模拟说明

本工具使用 Apple 开发者定位模拟服务。模拟位置会持续生效，直到点击“恢复真实定位”。部分 App 可以识别软件模拟位置。使用完成后，点击“恢复真实定位”，并在设备的地图 App 中确认定位已经恢复。
