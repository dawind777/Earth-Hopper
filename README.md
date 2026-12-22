# Earth Hopper

[English](#english) · [简体中文](#简体中文) · Website: [crescentarc.cc](https://crescentarc.cc/)

---

## 简体中文

**Earth Hopper** 是一款采用 **Liquid Glass** 悬浮玻璃界面的 macOS 定位模拟工具，通过 Xcode 的 `devicectl` 将开发者模拟位置发送到已配对的 iPhone 或 iPad。

### 主要特性

- **Liquid Glass 悬浮界面**：原生 macOS 26+ `.glassEffect` / `GlassEffectContainer` 液态玻璃控件（macOS 14+ 自动兼容回退），地图画布纯净沉浸。
- **地点搜索**：内置 Apple `MapKit` 原生搜索，支持中英文地名、POI 与街道地址联想，点击即可平滑跳转。
- **定位历史记录**：自动保存最近 20 条模拟位置并后台解析地名，支持一键跳转、单条删除、清空，且下次启动自动恢复上次位置。
- **USB & Wi-Fi 多设备支持**：自动发现已配对的 iPhone / iPad，顶部 HUD 实时显示连接状态，并自动准备 Xcode 开发者服务。
- **GCJ-02 → WGS-84 坐标转换**：默认开启，适配中国大陆地图坐标；输入标准 WGS-84 坐标时可一键关闭。
- **中英文界面切换**：支持在系统菜单栏 **Earth Hopper → 语言 / Language** 中实时切换简体中文与英文。
- **检查更新**：在 **关于 Earth Hopper** 窗口中支持一键检查 GitHub Releases 最新版本。

### 系统要求

- macOS 14.0 或更新版本
- 已安装 Xcode 且可用 `xcrun devicectl`
- iPhone / iPad 已信任当前 Mac、与 Xcode 配对并开启**开发者模式**
- 无线连接时，Mac 与设备需处于同一支持 IPv6 通信的 Wi-Fi 网络

### 使用方法

1. 打开 `outputs/Earth Hopper.app`，通过 USB（或已配对的同局域网 Wi-Fi）连接设备。
2. 在顶部搜索框搜索地点、从「历史记录」选择，或在地图上直接点击 / 输入经纬度。
3. 点击**「应用模拟位置」**即可生效；使用完成后点击**「恢复定位」**还原真实定位。

### 从源码编译

```bash
xcrun swiftc -Xfrontend -disable-sandbox -parse-as-library \
  -module-cache-path /private/tmp/earth-hopper-module-cache \
  -target arm64-apple-macos14.0 work/LocationApp.swift -o /private/tmp/EarthHopper
```

已打包的应用位于 `outputs/Earth Hopper.app`。

---

## English

**Earth Hopper** is a macOS location simulation tool featuring a **Liquid Glass** floating interface. Pick any point on Apple Maps, search places, or jump from your history, and send simulated developer locations to paired iPhones and iPads via Xcode `devicectl`.

### Features

- **Liquid Glass UI**: Floating glass HUD and control dock built with native macOS 26+ `.glassEffect` / `GlassEffectContainer` (with graceful macOS 14+ material fallback).
- **Place Search**: Built-in native Apple `MapKit` search with live suggestions for addresses, cities, and POIs—no API key required.
- **Location History**: Automatically saves your last 20 simulated coordinates with reverse-geocoded place names, restores your last spot on launch, and lets you jump back in one click.
- **USB & Wi-Fi Device Support**: Automatically discovers paired iPhones and iPads over USB or Wi-Fi and prepares Xcode developer services in the background.
- **GCJ-02 → WGS-84 Conversion**: Built-in toggle for mainland China map coordinates; disable when entering raw WGS-84 coordinates.
- **Bilingual UI (English / 简体中文)**: Switch languages live from the menu bar (**Earth Hopper → Language / 语言**).
- **Update Checker**: Check for the latest GitHub Releases directly from **About Earth Hopper**.

### Requirements

- macOS 14.0 or later
- Xcode installed with `xcrun devicectl` available
- iPhone or iPad trusted by your Mac, paired with Xcode, and with **Developer Mode** enabled
- For wireless use, both Mac and device must be on the same Wi-Fi network supporting IPv6 device communication

### Usage

1. Launch `outputs/Earth Hopper.app` and connect a paired iPhone or iPad via USB or Wi-Fi.
2. Search for a place in the top bar, pick from **History**, tap on the map, or enter coordinates directly.
3. Click **Apply Location** to simulate, and **Restore** when finished to clear the simulated location.

### Build from Source

```bash
xcrun swiftc -Xfrontend -disable-sandbox -parse-as-library \
  -module-cache-path /private/tmp/earth-hopper-module-cache \
  -target arm64-apple-macos14.0 work/LocationApp.swift -o /private/tmp/EarthHopper
```

The pre-packaged app bundle is located at `outputs/Earth Hopper.app`.

---

> Made by [CrescentArc](https://crescentarc.cc/) · Uses Apple Developer Location Simulation Services. Remember to restore real location after testing.
