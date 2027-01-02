# 变更记录

[中文](changes.md) | [English](../changes.md)

每个版本改了什么。日期以 UTC 计，是每个版本在 GitHub 上发布的那一天。0.3.0 之前的版本见 [GitHub Releases 页面](https://github.com/version-fox/vfox-php/releases)。

## 未发布

- `vfox link --detect php` 现在能在 Windows 上找到 mise 安装的 PHP，并在所有平台上读取 `MISE_DATA_DIR`。Windows 的 NTS 构建按具体版本链接，例如 `php@8.3.26-nts`（[#65](https://github.com/version-fox/vfox-php/issues/65)）。
- 在 Linux 和 macOS 上，`vfox install php@8.4 --as web` 会编译插件选定的发布版本，并以指定的副本名安装。
- 在 Linux 和 macOS 上，对于 mise 安装的版本，`vfox link --detect php` 现在链接该版本自己的文件夹，例如 `installs/php/8.3.26`。此前它链接的是 mise 的 `installs/php/8`，而 mise 会让它指向最新的 8.x，所以已链接的版本背后的 PHP 会改变（[#64](https://github.com/version-fox/vfox-php/issues/64)）。
- 在 Linux 和 macOS 上，`PATH` 上已有 PHP 的机器现在可以构建 PHP 8.1 到 8.4。此前 `make` 会用那个 PHP 重新生成 `Zend/zend_vm_opcodes.h`，构建因 `error: operator '==' has no left operand` 而停止。现在构建使用源码包自带的文件（[#67](https://github.com/version-fox/vfox-php/issues/67)）。
- Windows：安装文件夹的路径含有非 ASCII 字符、撇号、`%` 或 `^` 时，例如 `C:\Users\José` 和 `C:\Users\O'Brien`，现在可以安装 PHP。此前安装会失败，错误信息却归咎于 Visual C++ Redistributable 或 Composer 的下载。如果路径含有 Windows 系统代码页中没有的字符，PHP 找不到它的 `php.ini`；如果路径含有 `;` 或 `%TEMP%` 这样的变量名，PHP 无法启动。现在安装会在这些情况下指出该文件夹（[#47](https://github.com/version-fox/vfox-php/issues/47)）。
- 在 Linux 和 macOS 上，安装路径含有撇号时（例如 `/home/O'Brien` 下的 `VFOX_HOME`）也能构建 PHP。此前 `./configure` 会因 `config.status` 中的语法错误而停止。现在这样的路径与含空格的路径处理方式相同：PHP 在另一个目录里构建，安装路径链接到该目录（[#53](https://github.com/version-fox/vfox-php/issues/53)）。
- Linux：PHP 7.4 之前的版本构建出的 gd 现在支持 JPEG。JPEG 头文件随构建本来就需要的 `libgd-dev` 一起安装。自 0.3.3 起，这些版本缺少 `imagecreatefromjpeg` 和 `imagejpeg`，而安装没有任何提示（[#50](https://github.com/version-fox/vfox-php/issues/50)）。
- Windows：对于当前发布版本，vfox 现在用 windows.php.net 公布的 sha256 校验 PHP 的 zip。此前所有 Windows 构建安装时都会提示 `Checksum is not provided, skip verify`。存档中的发布版本仍然如此，因为 windows.php.net 没有为它们公布 sha256（[#46](https://github.com/version-fox/vfox-php/issues/46)）。

## 0.3.5（2026-12-07）

- Windows：Composer 安装器现在按下载到的原始字节写入磁盘。此前它以文本模式写入，在 mise 于 Windows 上运行的 Lua 中，这会把每个 LF 变成 CRLF，使它的 sha384 对不上，安装因 `The Composer installer does not match the sha384 that Composer publishes` 而停止（[#41](https://github.com/version-fox/vfox-php/issues/41)）。
- Windows：除了注册表中没有记录运行库之外，注册表中记录的 Visual C++ v14 Redistributable 比构建 `php.exe` 的 Visual C++ 工具集更旧时，安装也会补装它。PHP 8.6 由 Visual Studio 2026（工具集 14.51）构建，而插件从 `aka.ms/vs/17` 安装的是 Visual Studio 2022 的运行库（14.44），所以 PHP 8.6 的 `php.exe` 无法启动，`vfox install php@latest` 因 `php.exe does not start` 而失败。现在插件从 `https://aka.ms/vc14/vc_redist.x64.exe`（x86 版 PHP 用 `vc_redist.x86.exe`）下载最新的 v14 Redistributable，这也是 windows.php.net 给出的链接。工具集取自 `php.exe` 的 PE 头中的链接器版本；读不到它或注册表中的版本时，安装照旧进行。
- Windows：运行库的安装器改用 `http.download_file` 下载，它按字节原样写入文件。`http.get` 返回的是文本，mise 会按 UTF-8 解码，这会改写可执行文件中每个不是有效 UTF-8 的字节，安装器因此永远无法通过签名核对。没有 `http.download_file` 的 0.4.0 之前的 vfox 仍然使用 `http.get`。下载失败的错误信息现在会说明失败的原因。
- Windows：安装过程中的批处理文件改用 `call "<路径>"` 启动。在 mise 下，路径含空格（例如用户名带空格的用户目录）时，`cmd.exe` 根本无法运行它们，每次安装都会以 `php.exe does not start` 停止。vfox（1.0.13 及以后）用 `cmd /d /c` 运行命令，mise 用 `cmd /s /c "..."`，所以以引号开头的命令行在两者中的解析并不一致。
- Windows：无法写入 `composer.bat` 时安装会失败，与写入其他文件失败时一样，不再在没有 `composer` 命令的情况下结束。
- 开发：Windows E2E 除 vfox 外也用 mise 安装 PHP，上面三个只在 mise 下出现的 bug 它都能发现。再加两个容器用 mise 安装最新的 PHP，分别在没有 Visual C++ 运行库的机器上，和装有 Visual Studio 2022 运行库的机器上；另有一个 Windows (mise) job 用 `jdx/mise-action` 在 runner 上安装。这两个容器与其他运行共用镜像，所以只多约一分钟。
- Linux 和 macOS：PHP 5.3 到 5.5 中最旧的发布版本（5.3.2 到 5.3.26、5.4.0 到 5.4.21 以及 5.5.0 到 5.5.4）改从 `museum.php.net` 下载。`www.php.net/distributions` 没有它们，所以 `vfox search` 列出的这 52 个版本在 `vfox install` 时都会得到 404。php.net 为这些版本公布的是 md5 而不是 sha256，vfox 用它校验下载的文件。
- Linux：构建不再要求系统有 `curl` 程序。构建改用 Lua 之后，Composer 的安装器由 vfox 的 HTTP 模块下载，所以没有 `curl` 的系统会被无谓地拒绝。

## 0.3.4（2026-11-17）

- Linux 和 macOS：插件只传入所构建的 PHP 版本所接受的 configure 选项，覆盖 PHP 5.3 到 8.5。此前每个版本都会传入全部选项。configure 会忽略它不认识的选项，但会发出警告，因此 PHP 8 的构建会打印 PHP 8 已不再有的选项的警告，例如 `--enable-wddx`、`--with-xmlrpc` 和 `--with-mysql`。构建得到的扩展不变。
- Linux 和 macOS：构建不再传入 configure 会发出警告的选项：PHP 7.4 起不再传入 `--with-pear`，PHP 8.4 起不再传入 `--with-mhash`。因此 PHP 7.4 及以后的版本默认不带 PEAR，不会安装 `pear` 和 `pecl`，除非设置 `PHP_WITH_PEAR`；PHP 8.4 及以后的版本默认没有 mhash 函数，除非设置 `PHP_WITH_MHASH`；`hash_*` 函数（PHP 始终内置）不受影响。`PHP_WITHOUT_PEAR` 仅对 PHP 5.3 到 7.3 有效，`PHP_WITH_PEAR` 仅对 PHP 7.4 及以后的版本有效，`PHP_WITH_MHASH` 仅对 PHP 8.4 及以后的版本有效。
- Linux 和 macOS：构建 PHP 的代码改用 Lua 编写（`lib/php_build.lua`），shell 脚本 `bin/install` 已删除。选项、依赖检查、构建和 Composer 的行为与之前一致。原来 `bin/install` 的 Go 测试改为 Lua 测试：`tests/php_build_test.lua` 在假机器上运行，`tests/php_build_brew_test.lua` 在 macOS 上对照 Homebrew 检查选项。
- macOS：PHP 7.4 及以后的版本改为传入不带目录的 `--with-libedit`，因为 configure 通过 pkg-config 查找 libedit，而 PHP 7.4 到 8.5 对带目录的参数都会发出警告。PHP 5.3 到 7.3 仍然传入目录，因为 configure 要在那个目录里查找 libedit。
- Windows：Visual C++ 运行库安装器的退出码改为从安装过程写出的文件中读取，因为 vfox 的 `os.execute` 只报告成功或失败。要求重启的安装（退出码 3010）不再导致安装失败；未签名的安装器、Windows 没有启动的安装器，以及 PowerShell 失败的专门提示也会重新显示。

## 0.3.3（2026-11-15）

- 开发：开发容器；Linux 和 Windows 的 Go 端到端套件，在容器里用 vfox 安装 PHP；CI 中的 lint、格式和 license 头检查；中英文文档。
- Linux：插件在编译之前检查构建依赖：编译器、`make`、`autoconf`、`pkg-config` 和 `curl`，以及 configure 选项所用的库。缺少任何一项，安装会立即停止，消息会列出每个缺失的项目及其 Debian 或 Ubuntu 软件包。此前，安装要等到长时间编译之后才会在 configure 或 make 中失败。见[平台](platforms.md#linux)。
- Lua 和 shell 源文件带上了 Apache-2.0 的 license 头。
- Linux 和 macOS：PCRE JIT 默认开启，与 PHP 一致。`PHP_WITHOUT_PCRE_JIT` 用来关闭它。此前这个变量的判断条件写反了，构建默认关闭 JIT。
- Linux：gmp 和 sodium 通过系统的库缓存及其头文件查找，不再使用 `locate`。JPEG 和 PNG 来自系统的 libgd，因为构建使用 `--with-external-gd`，所以旧的 `--with-jpeg-dir` 和 `--with-png-dir` 选项已经去掉。
- Linux 和 macOS：Composer 安装器下载到 PHP 的 `bin` 目录，而不是安装开始时所在的目录。
- Linux 和 macOS：安装路径可以含有空格。PHP 在不含空格的目录里构建和安装，安装路径链接到该目录（见[平台](platforms.md#linux)）。此前 PHP 无法构建到这样的路径。`vfox uninstall` 通过新增的 `PreUninstall` 钩子删除构建目录。configure 参数逐个传递。
- Windows：安装路径可以含有空格，Composer 的各个步骤会给路径加引号。
- Windows：Composer 安装器在运行前会与 Composer 公布的 sha384 核对，与 Linux 和 macOS 一致。
- Windows：没有 Visual C++ 运行库时 `php.exe` 无法启动，此前安装会报告 sha384 不一致。现在，注册表未记录该运行库时，安装会补装 Microsoft Visual C++ 2015-2022 Redistributable：下载 Microsoft 的构建，核对它确由 Microsoft 签名，并在 Windows 询问是否允许后静默运行。然后运行 `php.exe`，如果它仍无法启动，安装停止（见[平台](platforms.md#windows)）。
- Windows：文件名带 rebuild 号的 NTS 构建（如 `8.5.12-1-nts`）现在会被列出，也能安装。
- 所有平台：`vfox link --detect php` 可以找到机器上已有的 PHP 安装，并链接你选择的那些。它通过 `Detect` 钩子实现，需要 vfox 1.1.0 或更新版本。见[机器上已有的安装](link.md)。
- Linux 和 macOS：`vfox install php@<版本>-zts` 用发布版本的源码构建线程安全（ZTS）的 PHP。不带后缀的版本仍是 NTS 构建。PHP 8.0 及以后用 `--enable-zts` 配置，PHP 5.x 和 7.x 用 `--enable-maintainer-zts` 配置。
- Linux、macOS 和 Windows：`vfox use` 给出版本系列或主版本时，选的是该发布版本的默认类型构建（即不带后缀的名字），和 `vfox install` 一致，不会选中 `-zts` 或 `-nts` 构建。要选它们，需要把名字写出来。

## 0.3.2（2026-09-12）

- 可选依赖的诊断信息（如 `gmp not found`）改为输出到 stderr，不再混进 configure 参数里。

## 0.3.1（2026-09-12）

- 恢复了 PHP 版本发现和平台安装。
- 发布改由共享的插件工作流完成。
- CI 在选择 PHP 之前先初始化 vfox，并校验 vfox 管理的 PHP。
- CI 不再保留空的旧版配置文件。

## 0.3.0（2025-09-29）

- Linux 支持 LTS 版本。
- 下载使用重定向后的 URL。
- 不使用 Homebrew 时，Linux 构建会在找到 gmp 和 sodium 的情况下把它们包括进来。
- 更新了 README。
