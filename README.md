# CarEdit

iOS 上的 `.car` 资源目录编辑器 —— 从 [Santander](https://github.com/SerenaKit/Santander) 里把 Asset Catalog（`.car`）编辑器单独拆出来，做成一个可以侧载（非越狱）的 App。

## 功能

- 导入 / 导出 `.car` 文件（文件 App、AirDrop、Open in）
- **已安装 App**：在 iOS 27.0–27.2.1 上开启沙盒访问后，直接列出 `/var/containers/Bundle/Application` 里的 App，浏览并把微信等 App 包内的 `.car` 复制到资料库打开
- **App 图标快捷替换**：点进 App 直接看到当前亮色 / 深色主屏幕图标，点一下即可选图或自动生成深色版
- **写回 App 包**：先备份原 `.car` → 开写入窗口 → 改所有权 → 就地覆写 → 还原所有者，支持一键还原
- 按类型分组浏览全部资源：图片、图标、图片集、颜色、PDF、SVG、原始数据
- 网格 / 列表两种布局，支持搜索与按类型筛选
- 大图预览与完整元数据（像素尺寸、缩放、idiom、外观、色域、元素 / 部件、数据大小）
- **替换图标 / 图片并直接写回 `.car`**
- **为图标添加 iOS 18「深色 / 着色」外观变体**（choose an image or auto-generate；克隆原 rendition key，仅替换 appearance 槽位并补 APPEARANCEKEYS 行）
- 导出单张 PNG、整套 PNG 目录，或分享修改后的 `.car`
- 删除单个资源
- Liquid Glass：iOS 26 上使用原生 `glassEffect`，iOS 16–25 回退到材质毛玻璃

## 实现说明

- `.car` 的读写走 iOS 自带的私有框架 `CoreUI`（`CUICatalog`、`CUIMutableCommonAssetStorage`、`CSIGenerator`、`CSIBitmapWrapper`），通过弱链接的 `.tbd` 桩接入，**不需要越狱，也不需要任何 `com.apple.private.*` 权限**。
- 界面为 SwiftUI；iOS 26 的真机由系统自动套用 Liquid Glass，自定义面板调用 `glassEffect`。
- 普通文件都留在 App 沙盒内；只有「已安装 App」在用户手动开启后才会走内核引擎读取其它 App 的安装目录。

## 已安装 App（沙盒访问引擎，只读验证版）

从 [FilzaJailed27](https://github.com/34306/FilzaJailed27) 移植了沙盒逃逸部分，裁剪掉了所有 Filza 专属 Hook：

- `Vendor/Terminus/terminus/` —— Terminus 引擎（ANE 内核读写 + kernel patchfinder，仅 iOS 27.0–27.2.1，即 build `24Axxx` / `24Bxxx`）。ANE 载体模板（HWX）通过链接器 `-sectcreate` 嵌进主程序 `__HWX` 段。
- `Vendor/Terminus/terminus_bridge.*` —— 来自 FilzaJailed27 的桥接层：签发并消费 `/` 与 `/private/var` 的沙盒扩展令牌，同一次开机内缓存复用。
- `Vendor/Terminus/TerminusController.*` —— CarEdit 自己的 ObjC 包装，供 Swift 调用。

行为：

1. 进入「已安装 App 页」点「开启访问」时才运行引擎；首次需要联网下载对应系统的 kernelcache（约 1–3 分钟）。
2. 开启后浏览 App 列表；App 页面顶部「App 图标」卡片直接显示亮色 / 深色图标，点图标即可替换（写入的是资料库副本）。
3. 点「写回 App 包」才会改 App 包里的原文件：`terminus_bundle_window` 开写入窗口 → `terminus_take_ownership` 改所有权 → 就地覆写 → `terminus_set_owner` 还原 → 关窗口；原文件先备份到 `Documents/CarEdit Backups/`，可「还原原文件」。
4. 写回会破坏 App 的资源签名封印，修改前建议先杀掉目标 App；图标缓存不处理，**重启设备后**才显示新图标。
5. 引擎每次运行的状态与日志会写入 `Documents/CarEdit Logs/`，页面里可查看、复制、导出（也出现在「文件」App 的 CarEdit 目录）。

注意：内核引擎本身有风险，失败时可查看导出的日志；仅支持上述系统版本，其它系统上「已安装 App」页只显示不支持说明。

## 构建

仓库只包含 `project.yml`，工程由 [XcodeGen](https://github.com/yonaskolb/XcodeGen) 生成：

```bash
brew install xcodegen
xcodegen generate
xcodebuild -project CarEdit.xcodeproj -scheme CarEdit -configuration Release \
  -sdk iphoneos -destination 'generic/platform=iOS' CODE_SIGNING_ALLOWED=NO archive
```

Terminus 引擎要求 **iOS 27 SDK**（`vm_statistics64` 的 `_Static_assert`），CI 用带 Xcode 27 的 `xcode-27` 运行器；`macos-26-intel` 的 SDK 26.5 编不过。

推送到 `main` 后 GitHub Actions 会自动编译并发布未签名 IPA（`CarEdit-x.y.z-n.ipa`），用自己的签名工具（AltStore / SideStore / ESign / Sideloadly…）重签安装。

## 目录

```
CarEdit/                 App 源码（SwiftUI）
Vendor/AssetCatalogKit/  本地 Swift Package：CoreUI 桥接 + .car 读写
Vendor/Terminus/         沙盒访问引擎（从 FilzaJailed27 移植，GPL-3.0）
project.yml              XcodeGen 工程描述
.github/workflows/       云端构建
```

## 许可

CarEdit 以 **GNU GPL-3.0** 授权（见 `LICENSE`）。

- `.car` 解析与写入逻辑改自 Santander / SantanderWrappers（MIT，© Serena），CoreUI 私有接口声明同样来自该 MIT 授权项目。
- 沙盒访问引擎移植自 [FilzaJailed27](https://github.com/34306/FilzaJailed27)（GPL-3.0）；其内置的 Terminus 为 GPL-3.0（© The Terminus Team，见 `Vendor/Terminus/terminus/LICENSE.txt`），libgrabkernel2 与 partial 为 MIT。

## 参考的代码源

CarEdit 的实现参考并移植了以下开源项目，感谢作者：

| 项目 | 许可 | 用在哪 |
| --- | --- | --- |
| [SerenaKit/Santander](https://github.com/SerenaKit/Santander) | MIT | `.car` 解析与写入（`Vendor/AssetCatalogKit`，CoreUI 私有接口声明同源于此） |
| [34306/FilzaJailed27](https://github.com/34306/FilzaJailed27) | GPL-3.0 | 「已安装 App」沙盒访问：`Vendor/Terminus` 桥接层与移植的 Terminus 引擎 |
| The Terminus Team — Terminus | GPL-3.0 | ANE 内核读写 + kernel patchfinder（`Vendor/Terminus/terminus`） |
| libgrabkernel2、partial | MIT | Terminus 内置依赖 |
| [huami1314/Facet](https://github.com/huami1314/Facet) | GPL-3.0 | 图标替换思路：分层图标拍平、整家族/全条目替换、IconServices 缓存失效、深色外观编号约定、respring 流程 |
| [Nouvborne/Ketamine](https://github.com/Nouvborne/Ketamine) | GPL-3.0 | NeoSpring respring（经 Facet 转引） |
| [rooootdev/neospring](https://github.com/rooootdev/neospring) | GPL-3.0 | NeoSpring 注销兜底（`Views/NeoSpringView.swift`） |
| [yonaskolb/XcodeGen](https://github.com/yonaskolb/XcodeGen) | MIT | 构建工具，由 `project.yml` 生成 Xcode 工程 |
