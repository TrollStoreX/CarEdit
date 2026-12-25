# CarEdit

iOS 上的 `.car` 资源目录编辑器 —— 从 [Santander](https://github.com/SerenaKit/Santander) 里把 Asset Catalog（`.car`）编辑器单独拆出来，做成一个可以侧载（非越狱）的 App。

## 功能

- 导入 / 导出 `.car` 文件（文件 App、AirDrop、Open in）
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
- 所有文件都留在 App 沙盒内，不联网。

## 构建

仓库只包含 `project.yml`，工程由 [XcodeGen](https://github.com/yonaskolb/XcodeGen) 生成：

```bash
brew install xcodegen
xcodegen generate
xcodebuild -project CarEdit.xcodeproj -scheme CarEdit -configuration Release \
  -sdk iphoneos -destination 'generic/platform=iOS' CODE_SIGNING_ALLOWED=NO archive
```

推送到 `main` 后 GitHub Actions 会自动编译并发布未签名 IPA（`CarEdit-x.y.z-n.ipa`），用自己的签名工具（AltStore / SideStore / ESign / Sideloadly…）重签安装。

## 目录

```
CarEdit/                 App 源码（SwiftUI）
Vendor/AssetCatalogKit/  本地 Swift Package：CoreUI 桥接 + .car 读写
project.yml              XcodeGen 工程描述
.github/workflows/       云端构建
```

## 许可

本项目代码 MIT。`.car` 解析与写入逻辑改自 Santander / SantanderWrappers（MIT，© Serena），CoreUI 私有接口声明同样来自该 MIT 授权项目。
