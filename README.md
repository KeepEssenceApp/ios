# KeepEssence iOS

KeepEssence 的 iPhone 原生 App 和分享扩展。

- **App**：读的界面。四个入口，顺序固定：今天、每日摘要、笔记、助手设置。
- **分享扩展**：在别的应用里点分享，选 KeepEssence，一个动作存入，不跳到 App。

接口只照 [`contract/openapi.yaml`](contract/openapi.yaml) 做（从 spec 仓库同步来的副本，不在这里改）。

## 目录

| 目录 | 内容 |
|---|---|
| `KeepCore/` | 本地 Swift 包，App 和分享扩展共用：接口客户端、数据类型、凭据存放、主题、文案、像密码内容的识别、离线队列、图片处理 |
| `App/` | App 的界面（SwiftUI） |
| `ShareExtension/` | 分享扩展 |
| `Shared/` | 两个目标共用的图（logo） |
| `UITests/` | 界面测试 |
| `fake/server.mjs` | 测试用的假核心，只在本机跑 |
| `scripts/` | 生成文案表和共用规则副本的脚本 |
| `project.yml` | 工程定义。`KeepEssence.xcodeproj` 由它生成 |

## 需要什么

Xcode 27、[xcodegen](https://github.com/yonaskolb/XcodeGen)（`brew install xcodegen`）。跑测试还要 Node 22。没有第三方依赖。

## 生成工程

```
xcodegen generate
```

改了 `project.yml`、加了或删了源文件之后都要再跑一遍。

## 构建和运行（模拟器）

```
xcodebuild build -project KeepEssence.xcodeproj -scheme KeepEssence \
  -destination 'platform=iOS Simulator,name=iPhone 17,OS=26.0' -derivedDataPath build/dd
```

或者用 Xcode 打开 `KeepEssence.xcodeproj`，选一个模拟器，点运行。

服务器地址缺省是 `https://keepessence.app`。登录页最下面有一行「服务器」，点开可以改，自己部署的人和本机测试用它。调试版允许连本机的 `http://` 地址，例如本机的核心 `http://127.0.0.1:8801`；发布版只走 HTTPS。

## 测试

单元测试（不需要模拟器）：

```
cd KeepCore && swift test
```

界面测试对着假核心跑。先起假核心（端口 8795，验证码永远是 `123456`，内容都是编的）：

```
node fake/server.mjs &
curl -X POST http://127.0.0.1:8795/__reset
xcodebuild test -project KeepEssence.xcodeproj -scheme KeepEssence \
  -destination 'platform=iOS Simulator,name=iPhone 17,OS=26.0' -derivedDataPath build/dd
```

这一条会把单元测试在模拟器里再跑一遍，加上界面测试：登录 → 今天 → 做动作 → 读每日摘要；批准一个短码；从 Safari 分享存入；用键盘改阅读字号（`ReadingSizeUITests`，两个用例，开头各自把假核心重置一次）。

要截图、换语言，加环境变量（前缀 `TEST_RUNNER_`）：

```
TEST_RUNNER_KE_LANG=en TEST_RUNNER_KE_SCREENSHOT_DIR=$PWD/build/screens xcodebuild test …
```

深色的截图先跑 `xcrun simctl ui booted appearance dark`。`docs/screens/` 里有一份浅色中文和一份深色英文的截图。

单元测试里有一组测试把 `Theme.swift` 和 spec 的 `design/tokens.css` 逐项比较（颜色的浅色和深色、圆角）。spec 是另一个公开仓库，要放在本仓库旁边（`../spec`），版本写在 `SPEC_REF`：

```
git clone https://github.com/KeepEssenceApp/spec.git ../spec
git -C ../spec checkout "$(grep -v '^#' SPEC_REF)"
cd KeepCore && KE_REQUIRE_SPEC=1 swift test
```

旁边没有 spec 时，这组比较会被跳过（`swift test` 仍然退出 0）。设了 `KE_REQUIRE_SPEC=1` 就改为失败；CI 总是设它，并把 spec 检出到 `SPEC_REF` 那一版。spec 的色表或圆角变了：先改 `Theme.swift`，再把 `SPEC_REF` 改成同一版。

提交前另有两个检查：

```
python3 scripts/strings.py --check       # 文案表齐全，没有词表里不用的词
ruby scripts/gen-shared-rules.rb --check # 共用规则的副本和契约一致
```

## 装到自己的手机上

1. 在 Xcode 的 Settings › Accounts 里登录你的 Apple ID。没有登录的话，命令行会报 `No Accounts`，签不了名。
2. 把 `project.yml` 里的 `DEVELOPMENT_TEAM` 换成你的团队编号，包名（`app.keepessence.ios`）换成你自己的，再 `xcodegen generate`。App Group 和钥匙串共享组跟着包名一起改（`project.yml` 和 `KeepCore/Sources/KeepCore/Store.swift` 里的 `group.app.keepessence.ios`）。
3. 手机用线连上电脑，解锁，点「信任」。
4. 构建并安装：

```
xcodebuild build -project KeepEssence.xcodeproj -scheme KeepEssence -configuration Debug \
  -destination 'generic/platform=iOS' -derivedDataPath build/dd-device -allowProvisioningUpdates
xcrun devicectl list devices
xcrun devicectl device install app --device <设备编号> \
  build/dd-device/Build/Products/Debug-iphoneos/KeepEssence.app
```

免费的个人团队签的包 7 天后过期，要重装。第一次打开前，在手机的 设置 › 通用 › VPN 与设备管理 里信任开发者。

## 文案和颜色

- 文案只有一份：`scripts/strings.py` 里的表（中、英），生成 `KeepCore/Sources/KeepCore/Resources/Localizable.xcstrings`。词取自 spec 的 `design/terms.md`。语言跟系统走。
- 存入完的那一句话（已存入、之前存过了、排着队、没存入的原因、像密码的那一问）不在表里，由核心给；离线时用 `GET /v1/meta` 缓存下来的那一份。
- 颜色、圆角、字号只在 `KeepCore/Sources/KeepCore/Theme.swift`，和 spec 的 `design/tokens.css` 一一对应，有测试比对。

## 阅读字号

接了硬件键盘时（在 Apple Silicon 的 Mac 上以兼容方式运行这个 iPhone 包，就是这种情况），App 在前台可以用键盘改字号：

| 按键 | 作用 |
|---|---|
| ⌘+（常见键盘上加号要按 ⇧，所以 ⌘⇧= 和 ⌘= 都算） | 放大一档 |
| ⌘− | 缩小一档 |
| ⌘0 | 回到标准字号 |

- 档位是 `ReadingScale.steps`：×0.8、0.9、**1.0**、1.1、1.25、1.4、1.6、1.8、2.0，相邻两档差 10% 到 15%。×1.0 是 `Theme.Size` 里的字号，也就是 tokens.css 的手机档，每台设备都从它开始。到头以后再按不变。
- 选的档位只存在这台设备上（App Group 的设置），下次打开还在；不上服务器，不跨设备。没有键盘的手机按不到这些键，界面和字号不变。分享扩展不跟，一直是标准字号。
- 视图里只写 `.font(Theme.body)` 这样的主题文字样式，不自己写字号。行距写 `.lineSpacing(scaled:)`，行数上限写 `.lineLimit(scaled:)`（按标准字号数行，放大后按比例多给几行，不会更早出现「…」）。弹层用 `keepSheet`，不直接写 `sheet`：弹层开着时底下的页面收不到键，所以每个弹层自己带着这几个键。这几条都有读源码的测试（`ReadingSizeSourceTests`）。
- 两处不跟到 ×2.0：四个入口下面的名字和大月历的日期数字，宽度是固定的，放大到 ×1.5 为止；登录页标志旁边的字标是标志的一部分，不变。系统自己画的字（导航栏标题和按钮、确认框、菜单）不跟。

## 踩过的坑

见 [docs/pitfalls.md](docs/pitfalls.md)。

## 许可证

[AGPL-3.0](LICENSE)。
