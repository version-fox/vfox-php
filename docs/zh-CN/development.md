# 开发

[中文](development.md) | [English](../development.md)

## 目录结构

```
metadata.lua            插件名、版本、主页、提示信息和最低 vfox 版本
hooks/available.lua     vfox search：发布版本列表
hooks/pre_install.lua   vfox install：选定发布版本，返回 URL、安装名和校验和；存档中的 Windows 构建没有校验和
hooks/post_install.lua  下载之后：Linux 和 macOS 上编译 PHP；Windows 上缺少运行库或运行库过旧时安装它，再写入 php.ini 并安装 Composer
hooks/env_keys.lua      选中 PHP 的 PATH
hooks/pre_use.lua       vfox use：版本对应的已安装 PHP；版本系列取默认类型的构建
hooks/detect.lua        vfox link --detect php：找出机器上已有的 PHP 安装
hooks/pre_uninstall.lua vfox uninstall：删除含空格或撇号的安装路径背后的构建目录
lib/detect_php.lua      在哪里查找 PHP 安装，以及如何为它们命名
lib/releases.lua        发布列表及其 URL：Linux 和 macOS 来自 php.net，Windows 来自 windows.php.net
lib/constants.lua       没有任何代码加载的 URL 常量
lib/util.lua            版本比较和文件辅助函数
lib/php_build.lua       在 Linux 和 macOS 上编译 PHP、安装 Composer
tests/*_test.lua        离线的 hook 和构建测试，由 tests/e2e 中的 `go test` 运行
tests/e2e/              容器端到端套件，以及仓库的 Go 检查，见 e2e.md
Injection.lua           vfox 注入对象的类型提示，从不加载
.devcontainer/          开发容器
.github/workflows/      CI
docs/、README*.md       文档；中文页面在 docs/zh-CN/ 和 README_CN.md
```

vfox 会加载 `metadata.lua`，在某个命令需要时调用对应的 hook，并把 `PLUGIN` 和 `RUNTIME`（`osType`、`archType`、`version`、`pluginDirPath`）放进作用域。`osType` 和 `archType` 是运行 vfox 的程序的 Go `GOOS` 与 `GOARCH`。

## 每个命令会运行什么

| 你运行 | Hook | 作用 |
| --- | --- | --- |
| `vfox search php` | `Available` | 列出发布版本，来自 `lib/releases.lua` |
| `vfox install php@8.4` | `PreInstall` | 解析版本，返回 URL、安装名和校验和：sha256，最旧的源码发布版本则是 md5；存档中的 Windows 构建没有校验和 |
| （下载之后） | `PostInstall` | Linux 和 macOS：由 `lib/php_build.lua` 编译 PHP；Windows：注册表未记录运行库，或记录的运行库比 `php.exe` 所需的更旧时安装它，再写入 `php.ini` 并安装 Composer |
| `vfox use php@8.4` | `PreUse` | 返回版本对应的已安装名字；版本系列取默认类型的构建，来自 `hooks/pre_use.lua` |
| `vfox use php@8.4` | `EnvKeys` | 把 `PATH` 设为安装目录下的 `bin`；Windows 上设为安装目录本身 |
| `vfox info php` | 无 | vfox 打印 `metadata.lua` 中的提示信息，其中有指向 README 的链接 |
| `vfox link --detect php` | `Detect` | 列出机器上已有的 PHP 安装，来自 `lib/detect_php.lua`；链接它不会移动安装 |
| `vfox uninstall php@8.4` | `PreUninstall` | Linux 和 macOS：删除含空格或撇号的安装路径所链接的构建目录，由 `lib/php_build.lua` 完成；Windows：什么也不做 |

## 那些要花时间才能找到的约定

- `PreInstall` 返回 `version`（它会成为安装的名字）和 `url`。在 Linux 和 macOS 上，它还返回 `sha256`，vfox 用它校验下载的文件。PHP 5.3 到 5.5 中最旧的发布版本是例外：php.net 为它们公布的是 md5 而没有 sha256，而且只有 `museum.php.net` 上有它们，所以 `lib/releases.lua` 为它们返回 `md5` 和 `museum.php.net` 的 URL。在 Linux 和 macOS 上，解析出的发布版本（含可能的 `-zts` 后缀）也会写入 `note`，供源码编译使用。Windows 的构建没有源码编译用的 `note`。
- 在 Windows 上，`PreInstall` 从 `https://windows.php.net/downloads/releases/sha256sum.txt` 读取所选构建的 `sha256`，并且只返回那 64 位数字，因为 vfox 直接比较它得到的字符串。这个文件只覆盖当前发布版本。存档没有这样的文件，所以存档中的构建没有校验和，vfox 会打印 `Checksum is not provided`。如果无法获取该文件，或者其中没有某个当前构建的那一行，安装会失败，而不是不经校验就继续。`Available` 不读取该文件，所以 `vfox search` 不会请求它。
- `PostInstall` 读取 `ctx.sdkInfo['php']` 中的 `path`。在 Linux 和 macOS 上，它优先用非空字符串 `note` 获取源码的发布版本，缺少该字段或其为空时才用 `version`。`vfox install --as` 指定的副本名会成为副本的 `version`，所以 `note` 保留了源码的发布版本。`CompileInstallPHP` 接受 `x.y.z` 形式的发布版本，版本上的 `-zts` 表示线程安全构建（即 `php_build.install` 的 `zts` 参数），其他形式都会失败。
- 未知版本会被按名字拒绝：`PHP version not found: <version>`。端到端套件会检查这条消息。
- 某个平台没有任何构建时，`lib/releases.lua` 会报 `No PHP releases found for <os>/<arch>`，Windows on ARM 就是这样报错的。
- Windows 列表中每个发布版本都有 TS 和 NTS 两项。TS 排在前面，所以版本系列选的是 TS，`latest` 也是 TS。
- 在 Windows 上，vfox 1.0.13 及以后的版本把 `os.execute` 和 `io.popen` 的命令交给 `cmd /d /c <命令>`，mise 则交给 `cmd /s /c "<命令>"`。`cmd.exe` 会去掉以引号开头的命令行的第一个和最后一个引号，所以两者对这样的命令行解读不同。请用 `@"<批处理文件>"` 启动批处理文件，不要以带引号的路径开头。在 Windows 上用 vfox 1.1.0 和 mise 2026.12.4 实测：`""<路径>""` 在 mise 下路径含空格时失败（`'""C:\dir' is not recognized`），不含空格时批处理虽能运行，但里面的 `%~dp0` 是错的；`"<路径>"` 在 vfox 下路径含括号或 `&` 时失败；`call "<路径>"` 在两者下都能运行批处理并带回它的退出码，但它会把路径中的每个 `^` 加倍，所以找不到 `a^b` 这样的文件夹。`@"<路径>"` 同样可行，而且没有这个问题。
- mise 的 `http.get` 以 UTF-8 解码并返回文本，会改写每个不是有效 UTF-8 的字节。可执行文件要用 `http.download_file` 下载，它按字节原样写入：下载失败时 vfox 返回原因，mise 则抛出错误。mise 在 Windows 上的 Lua 在模式里没有 `b` 时以文本模式打开文件，这会把每个 LF 变成 CRLF。必须按下载到的原始字节落盘的文件，例如由 PHP 做哈希的 Composer 安装器，用 `util.write_binary_file` 写入。批处理文件是文本，应当以文本模式写入：`cmd.exe` 读取的是 CRLF。
- `PreUse` 返回已安装的名字；没有匹配时返回用户写的版本。返回 nil 就会交给 vfox 对所有已安装名字做前缀匹配，那样 `8.4` 可能选中 `-zts` 构建。

## 测试

在 `tests/e2e` 中运行 `go test -short ./...`，即可运行全部单元测试：Go 检查、文档检查，以及 `tests/*_test.lua` 中的 Lua 测试。每个 Lua 文件是 `tests/e2e/lua` 中 `TestLua` 的一个子测试，在独立的 gopher-lua 解释器中运行，这正是 vfox 运行插件的解释器。新增 `*_test.lua` 文件无需改动任何代码或工作流。Test Plugin 工作流在 Ubuntu 和 macOS 上运行同一条命令。在 macOS 上，`php_build_brew_test.lua` 会对照这台 Mac 的 Homebrew 检查选项；在其他系统上它什么也不做。你也可以在本地用同样的方式运行：

```shell
cd tests/e2e
go test -short -count=1 -v ./...                                # 全部单元测试
go test -short -count=1 -v -run 'TestLua/hooks_test.lua' ./lua  # 单个 Lua 文件
```

`hooks_test.lua` 会替换 HTTP 客户端以及 JSON 和 HTML 模块，然后检查 hook 的返回值，包括带 NTS 构建的 Windows 发布列表、当前 Windows 构建的 sha256 以及没有它的各种情况、最旧源码发布版本的 museum 地址，以及 `PreUse` 在已安装名字中的选择。`windows_test.lua` 检查 Windows 上的安装：运行库（注册表查询及其记录的版本、构建 `php.exe` 的工具集、下载、安装器的签名核对、退出码以及 x86 的记录）、php.ini、Composer 安装器（即使文件像在 Windows 上那样转换换行符，它也必须按下载到的原始字节写入磁盘）及其 sha384 校验、带空格路径的引号，含有非 ASCII 字符、撇号、`%` 或 `^` 的安装路径，以及 PHP 无法使用的文件夹。`post_install_test.lua` 检查 Linux 和 macOS 的编译步骤：向构建要求什么，以及拒绝哪些版本。`pre_uninstall_test.lua` 检查删除 PHP 构建的步骤。`php_build_test.lua` 在假机器上检查构建（`lib/php_build.lua`）：各 PHP 版本的选项、macOS 的 formula 及选中的 OpenSSL、Linux 的构建依赖及提供它们的软件包、含空格或撇号的安装路径的构建目录、构建的各个步骤和失败后的清理，以及 Composer。假机器回答检查机器的命令，并记录编译 PHP 的命令。`php_build_brew_test.lua` 在 Mac 上把选项与 Homebrew 对照，在其他系统上什么也不做。`detect_test.lua` 检查能找到机器上哪些 PHP 安装、如何为它们命名，以及哪些不纳入：共享的系统目录、shims、vfox 自己的安装，以及不回应 `php -v` 的 PHP。容器套件见 [E2E 测试](e2e.md)。

## 本地检查

以下是 CI 运行的检查。开发容器里已经装好了固定版本；在其他环境里，请安装同样的版本：

```shell
stylua --check .                                # Lua 格式（stylua 2.5.2）；`stylua .` 用于格式化
lua-language-server --check . --checklevel=Warning
cd tests/e2e
gofmt -l .                                      # 没有输出即为格式正确
go vet ./...
go test -short ./...                            # 单元测试：Go、文档检查和 Lua 测试
cd ../..
actionlint                                      # 工作流（actionlint 1.7.12）
license-eye header check                        # license 头（SkyWalking Eyes 0.9.0）
addlicense -check -f .license.tpl tests/e2e/windows/*.ps1
```

`go test -short` 同样检查文档：两个目录的页面一一对应，每个页面都链接到另一种语言，每个相对链接都指向一个存在的文件。它还检查 `vfox info php` 打印的提示信息是否链接到 README。

## 发布

维护者在默认分支上依次选择 **Actions → Plugin → Run workflow**，输入不带 `v` 前缀的稳定插件版本号。共享工作流会更新 `metadata.lua`，创建版本提交和标签，并在本仓库发布 ZIP 和 manifest。不需要本地标签，也不需要额外的发布令牌。拉取请求只运行检查。

推送版本标签同样会发布，前提是 `PLUGIN.version` 已与标签一致。发布失败时，重新运行失败的任务即可继续。

该工作流跟随共享的 `@v1` 发布工具，更新该工具并不会发布本插件。包的约定和首次发布的要求见[共享工作流文档](https://github.com/version-fox/plugin-manifest-action)。

## 编写文档

英文页面在 `docs/` 中，中文页面在 `docs/zh-CN/` 中，文件名相同，中文 README 是 `README_CN.md`。每个页面开头都有一行指向另一种语言的链接。新页面要加入两份 README 的文档列表。`vfox info php` 打印的提示信息链接到 `README.md`，所以 README 要保留这些链接所需的内容。修改文档后，请运行 `go test -short ./...`。
