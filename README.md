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

## v1.7.1 修复（已安装 App 图标修改错乱 / 改不动）

- 内部链接 rendition 不再把共享大画布写进每个尺寸槽位，改为槽位尺寸的独立像素 rendition（旧写法会渲染成旧图标套小图）。
- 图标批量替换按图标家族匹配（AppIcon / AppIcon60x60 / AppIcon_1024…），不再只改 1024 一张；深色变体只克隆基础条目。
- 同一 App 的 .car 只保留一份工作副本，origin 每次刷新到当前容器路径，避免编辑/写回不是同一份、或写回旧路径。
- 写回后读回校验字节一致才报成功；所有权未真正转移时明确报错；备份文件名防同秒碰撞。
- App 包根目录有散装图标 PNG 时在图标卡片里提示（只改 .car 可能不变）。

## v1.7.2（直接修改 + 恢复按钮 + 不自动刷新目录）

- 图标卡片选图点「应用」后直接修改已安装 App：自动备份原始 .car 后写回 App 包并读回校验，不再需要手动点「写回 App 包」（写回失败时该按钮才出现用于重试）。
- 「恢复原始 car」按钮：恢复的是首次修改前自动备份的原始 .car（不是上一次修改前的中间状态），资料库副本同步恢复。
- 已安装 App 目录只在首次开启引擎时扫描一次并缓存；进出页面不再刷新，点「重新扫描」或下拉才刷新。单个 App 的 .car 列表同理，右上角按钮手动刷新。

## v1.7.3（系统生成深色图标识别）

- 深色图标来源识别：.car 的 APPEARANCEKEYS 注册了 UIAppearanceDark 且图标家族有对应 appearance 条目，才是 App 自带深色；否则是系统根据亮色图标运行时生成（.car 里没有深色图），卡片标注「系统生成」并显示模拟预览。
- 点深色图标写入自定义深色可覆盖系统生成；恢复原始 car 后回到系统生成。着色图标同理（ISAppearanceTintable）。

## v1.7.4（借鉴 Facet 的图标处理）

参考 huami1314/Facet（GPL-3.0）真改图标的做法补三点：

- iOS 26 分层液态玻璃图标：检测 iconstack（layout 1019）/ `<icon>_Assets/*` 图层，修改时拍平（删除分层条目）让系统回落到扁平图标，卡片有标注，恢复原始 car 可还原分层。
- 写回/恢复后调用 IconServices 私有接口失效该 App 的图标渲染缓存，不必等重启才可能看到新图标（仍建议注销/重启确认）。
- 图标家族有像素条目时跳过内部链接条目（链接会跟随共享像素更新），没有像素条目时才把链接转独立条目；写回落盘加 F_FULLFSYNC。

## v1.7.5（只显示根目录 Assets.car + 目录缓存落盘）

- 已安装 App 只列 .app 根目录下的 Assets.car，子目录/框架/扩展里的 .car 和其他名字的 .car 不再显示；扫描不再递归遍历整个包，速度快很多。
- 已安装目录缓存持久化到磁盘：只在首次（无缓存时）自动扫描一次，之后进出页面、重启 CarEdit 都直接用缓存，点「重新扫描」/下拉/单 App 刷新按钮才更新。

## v1.7.6（注销桌面立即生效）

- 修改/写回/恢复成功后弹窗可点「注销桌面立即生效」：先失效 IconServices 图标缓存，再 SIGKILL SpringBoard 让其重启重渲染图标，不用重启设备；图标卡片也有常驻「注销桌面」按钮。注销失败（引擎未开启等）会提示重启设备。

## v1.7.7（首次备份登记 + 文件收拢 + 注销诊断）

- 原始 car 备份按 bundleID 登记在 Backups/originals.json：只在首次修改时备份并记录，之后修改不再备份、不覆盖；恢复不产生新备份；App 更新路径变化后仍能按 bundleID 找到并恢复到当前路径。旧版备份会自动收养最早一份登记。
- 所有文件收进 Documents/CarEdit/（Library/Backups/Exports/Logs），主目录不再散落；旧文件夹首次启动自动迁移。
- 注销桌面：kill 失败时弹窗显示具体原因（找不到进程/kill errno），并增加 FrontBoardServices exitAndRelaunch 兜底通道。

## v1.7.8（移植 Facet 注销：NeoSpring 兜底）

- 注销桌面按 Facet 的顺序：先失效图标缓存 + SIGKILL SpringBoard；kill 被沙盒拒绝时自动切到 NeoSpring WebKit 注销（移植自 huami1314/Facet，GPL-3.0），全屏黑底进度页，超时显示 kill 失败原因并提示重启。

## v1.7.9（新图标）

- App 图标换成液态玻璃资源包方块（青蓝玻璃盒 + 滑出的图层），含浅色、深色、着色三套变体。

## v1.7.10（已安装列表显示真实图标）

- 已安装 App 列表每行显示该 App 自己的真实图标，直接从其 Assets.car 本地解码（不走 App Store：侧载 App 查不到且分地区），深色模式下 App 自带深色图标时自动显示深色版；解码在后台串行进行并缓存，读不到时回退字母徽章。

## v1.7.11（按 Facet 路径对齐图标生效）

- 用户实测 Facet 替换图标注销后立即生效，CarEdit 出现新图标闪一下又恢复默认。对照 Facet 源码后对齐两处：①改亮色图标时替换 car 内全部图标 rendition（themeElement 85/part 220，非深色外观），含着色条目、备用图标和其他图标名，不再只换主图标家族亮色条目——此前留下的原条目会被 IconServices 回落；深色槽位仍独立，恢复原始 car 可还原备用/着色多样性。②失效图标缓存时按 bundle 与全量两个入口都调用（Facet 同款），不再只调 bundle 入口、全量仅兜底。

## v1.7.12（Facet 式图标可替换检测）

- 对照 Facet 的三道检测补齐提示：列表行对无 Assets.car 的 App 标注「无 Assets.car · 图标不可改」；图标卡片检测不到 car 内图标条目时明确提示图标多半是散装 PNG、改 car 无法替换（不提供应用入口）；卡片新增检测行，显示 car 内图标条目总数与深色/着色/备用分布，改前就知道替换范围。分层图标与散装 PNG 警告此前已有。

## v1.8.2（回退原 UI + 检测结论前置）

- 按用户要求回退 v1.8.0/v1.8.1 的底部液态菜单，恢复原 UI：资源目录首页 + 右上角设置齿轮（关于与诊断）。其余修复（全条目替换、缓存双失效、检测、列表真实图标、新 App 图标）全部保留。
- 图标卡片新增检测结论横幅，放在图标瓷砖上方：散装 PNG 时橙色提示「图标更换可能无效」，分层图标提示拍平可能不完全生效，正常时绿色显示可替换与条目分布；car 内无图标条目时仍明确提示不可替换。

## v1.8.3（图标替换有效性检测：改前 + 改后）

- 改前检测：无可替换像素/链接图标条目时横幅红色提示「重编 Assets.car 失败，没有可替换的图标 rendition」；主图标名在 car 内无条目、散装 PNG、分层图标分别橙色提示可能无效；正常时绿色显示可替换像素条目数与深色/着色/备用分布，自带深色时注明改亮色不影响深色模式。
- 替换入口去掉假成功兜底：没有非深色图标条目时直接报错「重编 Assets.car 失败：没有可替换的图标 rendition」，与 Facet 同款文案。
- 改后验证：写回成功后直接读回 App 包内 car 的图标，与所选新图做像素差异比对，弹窗显示「已确认是新图 ✓」或「与新图不一致，替换可能无效」及差异百分比。

## v1.8.4（工作副本不再出现在主页）

- 替换图标时复制到资料库编辑的工作副本是内部临时文件，主页列表与文件计数/总占用只显示手动导入的 .car；已生成的工作副本自动从主页消失（文件保留，App 页面仍可达）。
- 每次替换时清理同一 App 的旧重复副本，只保留一份工作副本。

## v1.8.5（深色全条目替换 + 验证文案纠正）

- 深色写入范围与 Facet 对齐：已有深色条目时替换全部深色图标 rendition（含备用/其他图标名），没有时把全部非深色图标条目克隆进深色槽位；此前只克隆主图标家族（如只写 2 个尺寸），其余深色原图会让系统回落。
- 文件验证文案纠正：只证明 App 包 car 内写入了新图，不等于桌面已生效；深色另注明需桌面图标外观为深色/自动且系统深色。

## v1.8.6（深色外观编号修正 + Info.plist 声明检测）

- 深色外观编号按 Facet 约定 any=0、dark=2：此前合成深色时把 UIAppearanceDark 注册为 1，可能与亮色外观槽位冲突、系统不读；注册表读不到时的深色回退编号同步改为 2。已用旧版写过深色的 App 需重新改一次深色（或先恢复原始 car 再改）。
- 检测新增 Info.plist：未声明 CFBundleIconName 时横幅橙色提示系统可能不读 .car 外观变体；Info.plist 是签名特殊槽位，不直接修改。

## v1.8.7（主页清除缓存）

- 主页新增「清除缓存」入口：删除图标编辑工作副本、已安装 App 的原始 car 备份（含登记表）、已安装目录缓存与图标解码缓存，手动导入的 .car 不受影响；清除前弹窗警告原始备份删除后无法恢复真正的原始图标，下次修改会把当前文件当原始备份。完成后 toast 显示删除数量与释放空间。
- 设置开源许可新增 Facet（GPL-3.0）致谢。

## v1.8.8（浏览 .car 时 AppIcon 前排）

- 资源浏览：图标分组排在所有分组最前；每个分组内 AppIcon 开头的条目前排显示，其余按名称排序。

## v1.8.9（主页底部 Telegram 频道）

- 主页底部新增「Telegram 巨魔商店频道」入口，点按打开 t.me/iOS_TrollStore。

## v1.8.10（主页 car 预览用 AppIcon）

- 主页 .car 预览优先取最大的亮色 AppIcon 条目（无 AppIcon 时回退任意图标/最大图片）；缩略图去掉透明棋盘格与内边距，满幅裁剪成 iOS 圆角矩形图标样式。

## v1.8.11（重新扫描无反应修复）

- 重新扫描不再被卡住的扫描状态挡死：每次点按都发起新扫描并作废旧结果（generation 校验）；扫描中按钮显示转圈，完成后 toast 报 App 数量，失败 toast 报原因；点按时先尝试恢复缓存 token。

## v1.8.12（Terminus 开源协议全文）

- 设置「开源许可」新增「Terminus 协议全文」与「CarEdit 协议全文」按钮，打开 App 内打包的 LICENSE.txt / LICENSE 全文（可选中复制）。

## v1.8.13（主页入口文案与排版）

- 已安装入口改名「修改已安装应用图标」，小字改为「直接读取修改应用 .car 包内的资源目录（iOS 27.0 - iOS 27.2.1）」；入口图标与标题略放大，沿用原 UI 色调。
- 清除缓存入口移到主页底部、Telegram 频道上一行。

## v1.8.14（底部 Liquid Glass 页签：首页 / 导入）

- 底部新增系统 TabView 页签「首页 / 导入」，iOS 26+ 自动渲染原生 Liquid Glass 底栏；两页常驻不销毁，切回首页保留导航/搜索/滚动。
- CAR 资源工作台（导入按钮 + 文件统计）从主页移到「导入」页，附导入方式说明；主页只留修改已安装应用图标入口、car 列表、清除缓存与 Telegram。

## v1.8.15（修改已安装应用图标系统限制）

- 「修改已安装应用图标」硬限制为 iOS 27.0–27.2.1：其它系统入口置灰带锁，点按只弹提示（含当前系统版本），不进入已安装 App 页面；导入/浏览 .car 不受影响。

## v1.8.16（Telegram 频道图标）

- 主页 Telegram 入口图标换为用户提供的 Telegram 图标图，裁去白边后满幅显示并修剪为 iOS 圆角矩形（42pt、圆角 11）。

## v1.8.17（底栏加关于页签）

- 底栏三页签「首页 / 导入 / 关于」；原右上角齿轮设置整页挪到「关于」页签（版本、诊断、开源许可、创作者链接全保留），主页右上角只剩排序菜单。

## v1.8.18（同步补回两处）

- 补回 AppBundleWriter.archiveOriginal(appName:bundleID:carPath:completion:) 与 deleteBackup(_:)（来自 v1.8.1 分支 patch 6cac75c，手动存档原始 car / 删除存档）。
- .github/workflows/build.yml 恢复只监听 main 分支（on.push.branches: [main]）。

## v1.8.19（导入的 car 只在导入页显示）

- 导入的 .car 列表、「还没有 .car 文件」空状态、搜索与右上角排序全部移到「导入」页签；首页只留修改已安装应用图标入口、页脚、清除缓存与 Telegram。导入页含工作台、列表与导入方式说明。

## v1.8.20（搜索只在导入页）

- 下拉搜索只挂在「导入」页签且常显；首页无搜索框，下拉不会出现搜索。

## v1.8.21（图标修改页文案精简）

- 散装 PNG 横幅改为「包内含有其他图标 PNG，修改 .car 可能无效」；图标下深色说明、散装 PNG 重复段与长说明全部删除；「亮色图标」改「浅色图标」，「点按替换/自定义」改「点击替换/自定义」。

## v1.8.22（首页重构）

- 首页直接是「修改已安装应用图标」页（引擎卡 + 已安装 App 列表），不再有入口卡片；首页右上角清除缓存按钮（确认弹窗与原卡片一致）；Telegram 频道移到关于页第一行，关于页底部创作者卡片删除避免重复；首页其余内容清掉。

## v1.8.23（应用内 car 长按导出）

- 已安装 App 详情页的 .car 行支持长按：分享到其他软件（复制到 Exports 后弹系统分享面板）、导出到工作台（作为手动导入副本出现在导入页列表）。

## v1.8.24（深色图标不再模拟）

- App 没有明确的深色图标条目时，深色瓷砖显示「无深色图标 · 点击添加」空位，不再用压暗模拟图冒充系统生成效果（与桌面实际渲染不一致）。自带深色图标的照常显示真实图；点击空位仍可写入自定义深色。

## v1.8.25（无深色图标时不显示深色框）

- App 没有明确深色图标时，图标卡片只显示浅色图标框，深色预览框整个去掉；下方保留「添加深色图标」按钮可写入自定义深色。自带深色图标的仍双框显示。

## v1.8.26（深色框恢复）

- 深色图标框始终显示且可点击替换：读不到深色图标时框内为空位「无深色图标」，点击即可写入自定义深色；自带深色的显示真实图。不再显示系统生成模拟图。

## v1.8.27（界面精简）

- 导入页删除「导入方式」提示卡与「还没有 .car 文件」空状态；关于页删除 CoreUI 接口诊断、接收诊断、怎么用三张卡；开源许可新增各项目链接（SantanderWrappers、FilzaJailed27/Terminus、Facet、Ketamine、NeoSpring），点击跳转 GitHub。

## v1.8.28（标题与精简）

- 首页标题改为「修改应用图标」；App 详情页删除 .car 搜索框与 .car 数量显示（保留总大小与版本）。

## v1.8.30（设置页签 + AI/抠图深色图标 + 首页精简）

- 底栏四页签：首页 / 导入 / 设置 / 关于。设置页含 AI 接口设置（接口地址、API Key 存钥匙串、模型名、默认提示词可改可恢复、测试连接）与 Terminus 日志（查看/导出/复制，从首页移来）。
- 深色图标生成：本地抠图（Vision 主体提取，颜色填充兜底，深灰渐变 #282828→#101010 合成）与 AI 生成（OpenAI 兼容 images/edits）替代原压暗自动生成；生成后预览确认再写入。
- 首页标题改「应用图标」且与清除缓存按钮随页面滚动不置顶；引擎卡删除已开启行、日志按钮与底部说明。

## v1.8.31（抠图尺寸修复）

- 本地抠图不再按主体包围盒裁剪放大：Vision 蒙版取整幅、按原图标版式等比贴回（微缩 94% 留边），贴边的主体部分不再被切、尺寸与原图标一致。

## v1.8.32（备份版本感知）

- 原始备份记录 App 版本号。App 更新后首次修改时，旧版备份自动归档（文件名加 .v旧版本）、以当前包内新版原始 car 重新备份；恢复弹窗在备份版本与当前 App 版本不一致时警告，避免旧 car 写进新版 App。

## v1.8.33（深色生成说明文案）

- 深色替换页说明改为本地抠图与 AI 生成的说明（用户指定文案）；浅色说明「亮色」改「浅色」。

## v1.8.34（抠图原位贴回）

- 本地抠图主体改 100% 原尺寸原位置贴回（去掉 94% 缩小），只换背景。

## v1.8.35（多语言）

- 新增 11 种语言：简体中文、繁体中文、英文、日文、韩文、越南文、西班牙文、法文、德文、葡萄牙文（巴西）、俄文，跟随系统语言自动切换。
- 系统语言不在支持列表时回退英文（CFBundleDevelopmentRegion=en）；中文用户仍显示中文原文。
- 实现：中文原文作 key，341 条文案经 L() / NSLocalizedString 查 Localizable.strings；AI 默认提示词保持中文不翻译。
