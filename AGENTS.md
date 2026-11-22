# AGENTS.md：AI 编程代理指南

RowPen 是一款 macOS 原生图形客户端，用于操作本地 SQLite 数据库文件。它派生自 Sequel Ace，后者派生自 Sequel Pro。改为操作本地文件后，项目移除了原客户端的网络通信协议、SSH 隧道、服务端功能和全部遥测功能。最低部署版本为 macOS 13.5（Ventura）。使用 13.5 及以前版本已提供的 API 无需检查系统版本，使用 macOS 14 或更高版本引入的 API 时必须检查可用性。

## 项目结构

- Xcode 工程为 `rowpen.xcodeproj`，构建方案（Scheme）为 **RowPen Debug**。构建目标（Target）和产物均名为 **RowPen**。
- `Source/Controllers/`、`Source/Views/`、`Source/Interfaces/` 存放 AppKit 界面代码和 XIB 文件。
- `Source/Model/`、`Source/Other/` 存放模型、工具和扩展。
- `Source/Database/` 包含下文介绍的 SQLite 数据层。
- `UnitTests/` 存放 **Unit Tests** 目标的源文件。

体量最大的遗留文件有 `SPDatabaseDocument.m`（约 6300 行）、`SPTableContent.m`（约 5700 行）、`SPCustomQuery.m`（约 4100 行）和 `SPExportController.m`（约 4000 行）。这些文件正在逐步拆分，新增逻辑应优先放入独立的 `SA*` Swift 类型。

## SQLite 数据层

`Source/Database/` 取代了原先的网络通信协议框架。

- `SADatabaseConnection`（Objective-C）封装了 `libsqlite3`，负责打开和关闭连接、通过 `queryString:` 执行查询、转义、获取受影响的行数和最近一次插入的行 ID。它还提供 `databases`、`tablesFromDatabase:` 和 `tableStatusFromDatabase:` 等元数据查询方法。
- `SADatabaseResult`（Objective-C）将整个结果集缓存在内存中。表视图和查询视图使用其可变版本 `SADatabaseStreamingResultStore`。NULL 对应 `NSNull`，整数和浮点数对应 `NSNumber`，文本对应 `NSString`，二进制数据对应 `NSData`。
- `SADatabaseDataTypes` 定义列类型名称常量。`SADatabaseGeometryData` 仅用于兼容旧代码，SQLite 不会产生该类型的值。

编写数据层代码时请遵循以下约定。

- 新查询统一通过 `SADatabaseConnection` 执行。不要在其他位置打开 `sqlite3` 句柄。
- 执行语句时会逐行读取并保存数据，因此调用方可以跨线程持有查询结果。连接使用递归锁串行执行语句，通过 `sqlite3_interrupt` 取消执行。
- `_translatedMetadataQuery:` 将 `SHOW ...` 语句和对 `information_schema` 的查询转换为 SQLite 查询。新代码应使用原生元数据查询方法。`SHOW` 支持仅用于兼容旧调用点和用户脚本。
- 主数据库的模式名为 `main`，通过 `-databases` 可列出附加数据库。请使用双引号或反引号包裹标识符。
- 连接和版本统一命名为 `sqliteConnection` 和 `sqliteVersion`。修改旧控制器时也应沿用这些名称。

## 语言与界面开发

- **所有新增代码都使用 Swift。** 唯一的例外是 Objective-C 数据层，它衔接约 80 处旧 Objective-C 调用，并沿用原客户端的接口。其他位置不要新增 Objective-C 代码。应将逻辑提取到 `SA*` Swift 类型中，必要时在原处保留一层薄薄的转发代码。
- 新 Swift 类型使用 `SA` 前缀。`SP` 前缀表示源自 Sequel Pro 的遗留代码。
- 新界面在可行时使用 SwiftUI。沿用现有的托管方式，在标记为 `@objc final` 的 `NSWindowController` 子类中，通过 `NSHostingView` 承载 SwiftUI 根视图。可参考 `SAQueryFavoriteSaveWindowController`。
- 将 `body` 拆成多个计算属性，无法缩小 SwiftUI 重新计算视图的范围。应将开销较大的部分提取为独立的 `View` 结构体。持有 `@ObservedObject`、`Binding` 或闭包的子视图仍会重新求值。若这会影响性能，请显式实现 `Equatable` 并使用 `.equatable()`。不要传递用闭包构造的 `Binding(get:set:)`，应通过键路径（如 `$model.property`）或模型上的计算属性进行绑定。
- 与 Objective-C 互操作时，将类声明为 `@objc final class X: NSObject`。如果桥接会丢失 Swift 参数标签，请显式指定选择子。例如，`func font(from data: Data?)` 默认桥接为 `fontFrom:`，导致原有 Objective-C 调用失效，却不会给出提示。此时应声明 `@objc(fontFromData:)`。

## 构建与测试

```bash
xcodebuild -project rowpen.xcodeproj -scheme "RowPen Debug" \
  -configuration Debug -derivedDataPath .build/DerivedData \
  CODE_SIGNING_ALLOWED=NO build

xcodebuild -project rowpen.xcodeproj -scheme "Unit Tests" \
  -configuration Debug -derivedDataPath .build/DerivedData \
  CODE_SIGNING_ALLOWED=NO test
```

- 完整测试套件约有 1057 项测试，其中 60 项因环境条件跳过。其余测试必须全部通过。
- `.build/` 存放本地 DerivedData 和依赖包缓存，Git 已忽略该目录。
- SwiftPM 解析依赖时需要写入 `~/Library/Caches/org.swift.swiftpm`。如果文件沙箱限制写入，请在具备完整访问权限的环境中构建，或提前填充缓存，否则依赖解析会在编译开始前失败。
- 项目仅支持使用 `CODE_SIGNING_ALLOWED=NO` 在本地构建，尚未配置分发。

### Unit Tests 目标的注意事项

- 该目标**未设置 TEST_HOST**，而是直接将应用源文件编译到测试包中。测试直接引用应用类型，无需 `@testable import`。
- 测试涉及的 Swift 源文件必须**同时加入 RowPen 和 Unit Tests 两个目标**。
- 参与测试编译的 Swift 文件**不能引用项目内的 Objective-C 类型**，因为测试目标没有桥接头文件，无法访问这些类型。请将涉及 Objective-C 的桥接代码放在仅属于应用目标的文件中。
- 使用 Ruby 的 `xcodeproj` gem 或 Xcode 添加、移除测试文件，然后实际运行测试进行验证。仅检查 pbxproj 的差异不足以确认配置正确。

## 本地化

- 应用仅提供**英语（`en`）**、**简体中文（`zh-Hans`）**和**繁体中文（`zh-Hant`）**。`Resources/Localization/` 只能包含这三种语言对应的 `.lproj` 目录。
- 代码、XIB 和 SwiftUI 中所有用户可见的字符串，都必须在三份 `Localizable.strings` 文件中有对应的键。尽量复用完全匹配的已有键，并用注释向译者说明使用场景。
- 构建工具 `xibLocalizationPostprocessor` 会将 XIB 字符串合并到同一组本地化文件。修改 XIB 标题时，三份文件中对应的键也要一起更新。
- 运行 `plutil -lint Resources/Localization/*/Localizable.strings` 检查全部三份文件。
- 如果代码和 XIB 都已不再引用某个字符串，请从**全部三份**本地化文件中删除它。动态键很少见，通常检查一遍 `NSLocalizedString` 的键和 XIB 文本即可。

## 持久化与兼容性

- 归档和解档统一使用 `SAArchiving`。禁止使用 `NSArchiver`、`NSUnarchiver` 或 `NSKeyedUnarchiver.unarchiveObject(with:)`。必须保留读取旧式非键控归档的回退逻辑，移除后会导致旧用户设置丢失。
- 必须能读取旧版本写入的 `.spf` 会话文件和收藏夹 plist 文件。修改序列化逻辑时，请用包含旧数据的测试样本验证仍能正确解码。可参考 `UnitTests/SAKeyedArchiveCompatTests.swift`。
- 本机 SQLite 连接不使用钥匙串。旧 `.spf` 中的服务器连接凭据在读取时忽略。
- 用户通知使用 `SANotificationCenter`，禁止使用 `NSUserNotification`。
- 网页内容通过 `SAWebView` 使用 `WKWebView`，打印通过 `SAPrintUtility` 和 `SAHTMLPrintRenderer` 处理。禁止使用旧版 `WebView`。

以下是已知的遗留问题，请勿扩展相关实现。

- 部分表维护操作以及数据库重命名、复制操作仍会生成服务端数据库专用的 DDL，在 SQLite 上执行会失败。请将这些操作适配到 SQLite，或移除相应入口。
- `SADatabaseGeometryData` 仅用于兼容旧代码。

## Xcode 工程文件

- 工程使用传统分组，文件夹不会与文件系统自动同步。新增文件时，必须将其加入 `project.pbxproj` 并指定所属目标。
- 优先使用 Ruby 的 `xcodeproj` gem（通过 `GEM_HOME=.build/gems gem install xcodeproj` 安装），也可使用可用的 Xcode MCP 桥接工具。
- 在 Xcode 中打开工程期间，切勿手动编辑 pbxproj 文件。Xcode 会用内存中的工程配置覆盖磁盘上的改动。
- 修改工程文件后，运行 `plutil -lint rowpen.xcodeproj/project.pbxproj`，并实际构建一次，确认新增文件确实参与了编译。

## 提交规范

- 每次提交只做一项独立改动。标题遵循[约定式提交](https://www.conventionalcommits.org/zh-hans/v1.0.0/)，写成 `类型: 简短说明`，也可以加上范围，如 `fix(import): 修复 CSV 空字段解析`。
- 新功能用 `feat`，修复缺陷用 `fix`。其他常用类型有 `docs`、`refactor`、`perf`、`test`、`build`、`ci` 和 `chore`。破坏性变更可在冒号前加 `!`，或在提交页脚用 `BREAKING CHANGE:` 说明。
- 在提交正文中说明行为变化。涉及界面的改动（如打开文件、浏览表、编辑表结构或打印）应使用真实的 SQLite 文件验证，并在提交正文中注明验证情况。
