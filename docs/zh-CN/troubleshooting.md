# 问题排查

[中文](troubleshooting.md) | [English](../troubleshooting.md)

下面的提示来自插件、插件的构建，或者插件失败时的 vfox。每一条都说明了它的含义和对应的处理方法。

## `vfox requires hook support`

`vfox use -p` 会把 PHP 的选择写进项目，它需要先在 Shell 里激活 vfox。先激活，再运行命令：

```shell
eval "$(vfox activate bash)"          # bash 或 zsh
Invoke-Expression "$(vfox activate pwsh)"   # PowerShell
```

## `PHP version not found: <version>`

没有与你写的版本匹配的发布版本。请和 `vfox search php` 的列表对照。记住 `-nts` 只在 Windows 上存在，`-zts` 只在 Linux 和 macOS 上存在，并且两种后缀都需要完整的版本号，例如 `8.4.5-zts`，而不是 `8.4-zts`。见[版本与命名](versions.md)。

## `No PHP releases found for windows/arm64`

PHP 没有为这个架构发布构建。在 Windows on ARM 上没有可以安装的版本。

## `Failed to fetch PHP releases from <address>: ...`

插件无法读取发布列表；如果地址以 `sha256sum.txt` 结尾，则是无法读取 Windows 构建的校验和。地址就是它尝试访问的那个。用浏览器或 `curl` 打开它，确认能否访问。在代理后面时，请像配置其他下载一样配置 vfox 的代理。如果地址可以访问，再试一次：请求偶尔失败一次，第二次往往就成功了。

## `No sha256 for <file> in <address>`

在 Windows 上，windows.php.net 把这个构建列为当前发布版本，但它的 `sha256sum.txt` 中没有对应的一行，所以插件不会不经校验就安装它。请稍后再试，或从 `vfox search php` 中选择另一个版本安装。

## `The Composer installer does not match the sha384 that Composer publishes`

插件下载的安装器与 Composer 公布的不一致，所以插件删除了它，安装在 Composer 装好之前就停止了。请重新安装。如果每次都失败，说明你和 getcomposer.org 之间有东西（比如改写 HTTPS 响应的代理）在改动文件。在 Windows 上，这条消息只针对下载：如果 `php.exe` 无法启动，安装会改为报告那条错误，见 [Windows](#windows)。

## `Failed to install composer.`

插件无法用刚装好的 PHP 运行 Composer 的安装器。请先确认 PHP 能单独运行（`php -v`），以及 getcomposer.org 可以访问，然后重新安装。

## Linux 和 macOS

### `Failed to remove the PHP build behind <path>`

`vfox uninstall` 无法删除安装路径所链接的构建目录。构建目录是下列路径之一下的 `builds/<校验和>`，取其中第一个已设置且不含空格和撇号的：`$XDG_DATA_HOME/vfox-php`、`~/.local/share/vfox-php` 或 `/var/tmp/vfox-php-<uid>`。请检查该目录的权限，手动删除它，然后重新卸载。见[平台](platforms.md#linux)。

### `links to <target>, which is not a vfox-php build directory`

安装路径是一个链接，但它指向的目录不是插件创建的，所以 `vfox uninstall` 不会删除该目录，并且会停止。请用 `ls -l` 检查这个链接，如果不需要它，就手动删除该链接。

### `Compilation Failure: <command> did not succeed.`

构建的某一步失败了。消息里会写出那条命令：`./buildconf --force`、带着选项的 `./configure`、`make PHP=` 或 `make install PHP=`；消息上方的输出会说明原因。在 Linux 上，缺少软件包通常会更早以 `ERROR: PHP cannot be built, because these build dependencies are missing` 停止安装，构建根本走不到这一步。

### `gmp not found, not including in installation`

仅供参考。GMP 是可选的，没有它构建也会继续。要启用它，请在 macOS 上用 Homebrew 安装 `gmp`，或在 Debian 和 Ubuntu 上安装 `libgmp-dev`，然后重新安装。`sodium not found, not including in installation` 同理，它只在 PHP 7.2 及以后的版本才会打印：对应的软件包是 `libsodium` 和 `libsodium-dev`。

## Linux

### `ERROR: PHP cannot be built, because these build dependencies are missing`

插件发现构建需要的一些工具或库在系统上缺失。它在移动源码或编译之前就停止了。消息下方的各行列出每个缺失的项目，`sudo apt-get install` 那一行给出提供它们的 Debian 或 Ubuntu 软件包。安装这些软件包后，重新运行 `vfox install`。在其他系统上，请安装对应的软件包。完整列表见[平台](platforms.md#linux)。

## macOS

### `ERROR: Please install homebrew for OSX`

构建用 Homebrew 提供库。请先安装它，再安装[平台](platforms.md#macos)中列出的 formula。

### `ERROR: PHP 8.0.30 requires openssl@1.1`

PHP 8.0 及更早的版本使用 OpenSSL 1.1（`openssl@1.1`）编译，而 Homebrew 已不再通过常规的 formula 提供它。请安装兼容的 OpenSSL 1.1，或者设置 `PHP_CONFIGURE_OPTIONS` 并指向它。见[平台](platforms.md#openssl)。

## Windows

### `The Visual C++ Redistributable is not installed, and it could not be downloaded`

注册表中没有记录该运行库时，插件会从 aka.ms 下载 Microsoft Visual C++ v14 Redistributable。下载失败，所以安装在写入任何内容之前就停止了。失败的原因写在地址后面的括号里。请检查网络和代理，然后重新安装。若想自己安装，请从 [Microsoft](https://aka.ms/vc14/vc_redist.x64.exe) 安装 x64 版（x86 版 PHP 则安装 `vc_redist.x86.exe`），然后重新安装 PHP。错误信息中会给出适用于你的 PHP 的构建。

### `The Visual C++ Redistributable is older than this PHP needs`

注册表中记录了运行库，但它比构建这个 PHP 的 Visual C++ 工具集更旧。例如 PHP 8.6 需要 14.51 或更新的运行库，而 Visual Studio 2022 的运行库是 14.44。插件尝试安装最新版，但下载失败。其余情况与上面相同：安装在写入任何内容之前就停止了，请检查网络和代理后重新安装，或按错误信息中的链接自己安装该构建。

### `Windows did not start the Visual C++ Redistributable installer`

安装程序需要管理员权限，所以 Windows 会询问是否允许。如果你拒绝了提示，或 Windows 不允许提升权限，请重新安装并允许提示。你也可以按上面的方法自己安装该构建。

### `PowerShell could not check or start the Visual C++ Redistributable installer`

Windows PowerShell 在核对或运行安装程序之前就失败了，所以插件没有安装运行库，安装在写入 `php.ini` 或 Composer 之前就停止了。请按错误信息中的链接自己安装该构建，然后重新安装 PHP。

### `The Visual C++ Redistributable installer exited with code`

安装程序运行后失败，并返回了该退出码。请按错误信息中的链接自己安装该构建，然后重新安装 PHP。

### `is not signed by Microsoft, so it was not run`

下载的文件没有 Microsoft 的签名，所以插件没有运行它。改写 HTTPS 响应的代理或安全软件可能导致这种情况。请按错误信息中的链接自己安装该构建；如果这条消息再次出现，请检查代理。

### `php.exe does not start`

注册表已记录该运行库（或刚刚安装了它），但 `php.exe` 仍无法启动。请重启 Windows，然后重新安装 PHP。如果仍然失败，请从 [Microsoft](https://aka.ms/vc14/vc_redist.x64.exe) 安装最新的 Redistributable（x86 版 PHP 则安装 `vc_redist.x86.exe`），或在“应用和功能”中修复它（x64 或 x86 项），然后重新安装 PHP。

### `PHP cannot load its php.ini and extensions from <path>`

安装文件夹的路径很可能含有 Windows 系统代码页中没有的字符，例如英文版 Windows 上的 `张伟`。PHP 找不到这种文件夹中的 `php.ini`。请为 vfox 的 SDK 指定一个路径只含 ASCII 字符的文件夹，然后重新安装 PHP：

```shell
vfox config storage.sdkPath "C:\vfox-sdks"
```

使用 mise 时，请改为把 `MISE_DATA_DIR` 设为这样的文件夹。

### `PHP does not start from <path>`

安装文件夹的路径含有 `;`，或含有两个 `%` 之间的变量名，例如 `%TEMP%`。`php.exe` 在路径含 `;` 的文件夹中找不到它自己的 DLL，而 `cmd.exe` 会替换该变量。请按上文为 vfox 指定一个不含它们的文件夹，然后重新安装 PHP。

### `The code execution cannot proceed because VCRUNTIME140.dll was not found`

你自己启动 `php.exe` 时，如果该 PHP 缺少 Microsoft Visual C++ Redistributable，Windows 会显示这条提示。请从 [Microsoft](https://aka.ms/vc14/vc_redist.x64.exe) 安装 x64 版（x86 版 PHP 则安装 `vc_redist.x86.exe`），然后重新运行 PHP。`vfox install` 会在安装过程中补装它。

## 链接机器上已有的安装

### `vfox link --detect` 找不到 PHP

插件会查看常见的位置，[机器上已有的安装](link.md)列出了这些位置。与系统其他软件共享的目录里的 PHP 会被有意跳过：例如发行版装在 `/usr/bin` 下的 PHP，链接它就等于链接整个系统。这样的安装请手动链接：`vfox link php@<版本> <包含 bin 的目录>`。

## 其他

### 安装过程中出现了别的问题

用 `vfox --debug install php@<version>` 运行安装。vfox 会打印它向插件询问了什么，以及插件怎样回答。报告问题时请附上这些输出，见[问题追踪](https://github.com/version-fox/vfox-php/issues)。
