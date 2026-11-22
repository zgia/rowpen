# RowPen

RowPen 是一款 macOS 原生 SQLite 图形客户端，可打开本地数据库文件、浏览和编辑表、执行 SQL 查询及导出数据。

本项目由 [zGia!](https://github.com/zgia) 独立维护。RowPen 从 [Sequel Ace](https://github.com/Sequel-Ace/Sequel-Ace) 派生，沿用了它的编辑器、界面和素材，并把数据库连接层改为本地 SQLite。Sequel Ace 源自 [Sequel Pro](https://github.com/sequelpro/sequelpro)。RowPen 的问题和建议请提交到[本项目的 Issues](https://github.com/zgia/RowPen/issues)。

## 运行环境

- macOS 13.5 或更高版本，支持 Intel 和 Apple 芯片。
- 支持本地 SQLite 数据库文件，包括 `.sqlite`、`.sqlite3` 和 `.db`。
- 支持使用密码打开 SQLCipher 4 默认格式的数据库。解锁后，在“数据库”菜单选择“另存为无密码副本…”即可生成标准 SQLite 文件。密码仅用于当前连接。

## 从源码构建

安装完整的 Xcode 26 或更高版本。首次构建需要下载工程锁定的 Swift Package 依赖。在终端运行：

```bash
git clone https://github.com/zgia/rowpen.git
cd rowpen
xcodebuild -project rowpen.xcodeproj -scheme "RowPen Debug" \
  -configuration Debug -derivedDataPath .build/DerivedData CODE_SIGNING_ALLOWED=NO build
open ".build/DerivedData/Build/Products/Debug/RowPen.app"
```

运行单元测试：

```bash
xcodebuild -project rowpen.xcodeproj -scheme "Unit Tests" \
  -configuration Debug -derivedDataPath .build/DerivedData CODE_SIGNING_ALLOWED=NO test
```

<a name="privacy"></a>

## 隐私

RowPen 使用内置的 SQLCipher Community Edition 在本机读写普通和加密数据库。访问项目主页或反馈问题时，会在浏览器中打开 GitHub。提交 Issue 时，请移除示例数据库、查询文本和截图中的私人信息。

## 许可证与致谢

本项目的改动采用 MIT 许可证。Sequel Ace、Sequel Pro 和随项目分发的第三方代码与素材保留各自的版权和适用条款。主应用图标由 zGia! 使用 ChatGPT 制作，其余沿用的界面素材来自上游项目。

- [项目及上游许可证](LICENSE)
- [第三方授权、声明和来源](Resources/License.md)
- [上游开发者、翻译者和美术贡献者](Resources/Credits.md)

应用内也可通过「关于 RowPen」查看致谢和许可证。

## 用 Swift 扩展 Objective-C 类

项目中的大部分 Objective-C 代码对 Swift 编译器不可见。要用 Swift 扩展某个 Objective-C 类，请先在 `RowPen-Bridging-Header` 中引入该类的头文件。
