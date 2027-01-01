# E2E 测试

[中文](e2e.md) | [English](../e2e.md)

端到端套件在容器里用 vfox 安装 PHP，检查的是用户会检查的内容。它们是 `tests/e2e` 里的 Go 测试：`linux` 和 `windows` 各自为每个 PHP 版本运行一个容器，`common` 放两者共用的部分。Linux 套件还多运行一个容器，对应 `8.3.12-zts`，即线程安全构建，Windows 没有这个构建。在这个容器里，`vfox use` 的版本系列 `8.3` 必须以未安装失败，即版本系列不会选中线程安全构建。这个容器在构建之前还安装了 Ubuntu 的 `php-cli`，用来检查在 `PATH` 上已有 PHP 的机器上也能构建 PHP。另有一个容器用 mise 安装 PHP，用于检查 `vfox link --detect`。

离线的 Lua 测试（包括构建的测试）在 Test Plugin 工作流中运行，见[开发](development.md)。

## 在哪里运行

| 平台 | Runner | 运行方式 |
| --- | --- | --- |
| Linux amd64 | `ubuntu-latest` | Go 测试，使用 runner 上的 Docker |
| Linux arm64 | `ubuntu-26.04-arm` | 同上 |
| Windows x64 | `windows-latest` | Go 测试，使用 runner 上 Windows 容器模式的 Docker |
| Windows x64，mise | `windows-latest` | 不用容器：工作流用 `jdx/mise-action` 安装 mise，再由 `tests/e2e/windows/mise-runner.ps1` 用它安装 PHP |
| macOS | `macos-latest` | 不用容器：工作流直接在 runner 上安装 PHP |

E2E 工作流会在拉取请求、推送到 `main`、每周一次以及手动触发时运行。

## 开发容器

`.devcontainer/` 会打开一个带有固定版本工具的 Linux 环境：Go 1.27.1、Docker CLI、stylua 2.5.2、lua-language-server 3.19.1、vfox 1.1.0（用其 sha256 校验）、license-eye 0.9.0、addlicense 1.2.0、actionlint 1.7.12，以及构建 PHP 需要的软件包。宿主机的 Docker 套接字会被挂载进来，所以套件在宿主机的守护进程上启动容器，即 Docker-out-of-Docker。

用任何支持 Dev Containers 的工具打开即可：VS Code 中的 **Dev Containers: Reopen in Container**，或者命令行：

```shell
devcontainer up --workspace-folder .
devcontainer exec --workspace-folder . bash
```

使用 rootless Docker 的用户，请在打开容器之前在宿主机上导出 `DOCKER_SOCK="$XDG_RUNTIME_DIR/docker.sock"`。

`TESTCONTAINERS_RYUK_DISABLED=true` 已预先设置。Ryuk 会在宿主机的守护进程上发布一个端口，并等待套件回连它，而 Docker-out-of-Docker 的容器做不到这一点，所以套件会自己终止每个容器。

Windows 没有开发容器，因为 Dev Containers 规范不支持 Windows 容器镜像。Windows 需要在 Windows 宿主机上直接运行。

## 环境变量

| 变量 | 默认值 | 含义 |
| --- | --- | --- |
| `PHP_VERSION` | `latest 8.3` | 要安装的 PHP 版本，用空格分隔；每一项可以是 `latest`、主版本、主.次版本或完整版本；在 Linux 上，完整版本可以带 `-zts` 后缀 |
| `E2E_MAX_JOBS` | `2` | 同时运行的容器数 |
| `E2E_RETRY_ATTEMPTS` | `3` | `vfox search` 的尝试次数，每次失败后等待 10 秒的递增时间 |
| `MAKEFLAGS` | `-j2` | Linux 容器内的编译并行度；宿主机上设置的值会传入容器 |
| `PHP_WITH_PEAR` | 未设置 | PHP 7.4 及以后的 PEAR（`pear` 和 `pecl`），与 `vfox install` 中的设置相同；宿主机上设置的值会传入容器，运行时检查会要求二者都能运行 |
| `PHP_WITH_MHASH` | 未设置 | PHP 8.4 及以后的 mhash 函数，与 `vfox install` 中的设置相同；宿主机上设置的值会传入容器，运行时检查会要求每个版本都有 `mhash_count` |

## Linux

在开发容器里，或者在任何装有 Docker 和 Go 1.27.1 的主机上：

```shell
cd tests/e2e
go test -v -timeout 55m -run TestE2E ./linux
PHP_VERSION=latest MAKEFLAGS=-j8 go test -v -timeout 55m -run TestE2E ./linux
```

第二行只运行矩阵中的一个版本，并给 `make` 更多的并行任务，速度更快。`-zts` 容器、`VFOX_HOME` 含空格的那次运行和用 mise 的那次运行仍然会运行，所以它编译四份 PHP，而不是五份。镜像由 `tests/e2e/linux/Dockerfile` 构建，它把检出目录作为 CI 制作的那种插件压缩包带进去。每个容器都从源码编译自己的 PHP，需要几分钟。

## Windows

Windows 容器需要一台开启了 Windows 容器模式 Docker 的 Windows 宿主机，以及 Go 1.27.1。该套件使用 x64。基础镜像是 `mcr.microsoft.com/windows/servercore:ltsc2025-KB5122871-amd64`，它的 Windows 版本必须与宿主机一致，因为进程隔离要求如此。

```powershell
cd tests\e2e
go test -v -timeout 55m -run TestE2E .\windows
go test -v -timeout 55m -run 'TestE2E/mise' .\windows   # 只运行用 mise 的运行
```

镜像里除 vfox 外还有 mise，二者的版本和 sha256 都固定在 `tests/e2e/windows/Dockerfile` 中，要升级也改那里。`mise-runner.ps1` 只给 CI job 使用，在别处会拒绝运行。

## 套件检查什么

对每个 PHP 版本，按以下顺序检查：

1. **插件**：`vfox add -s` 安装压缩包，`vfox info php` 链接到 README。
2. **未知版本**：`vfox install php@99.0.0` 失败，并且报出版本号：`PHP version not found: 99.0.0`。
3. **安装**：`vfox install` 成功。在 Linux 上，其输出中会有 `Verifying checksum` 和 64 位的 sha256，因为 PreInstall 传入了 php.net 的 sha256。在 Windows 上也是如此，而且这些数字必须出现在 windows.php.net 的 `sha256sum.txt` 中；只有存档中的构建没有。在 Windows 上，镜像里没有 Visual C++ 运行库：安装前，加载器的搜索路径上没有任何文件夹含有 `vcruntime140.dll`；安装后 `System32` 中有它，因为是插件装上的。安装的输出中会显示安装它的助手脚本。
4. **选择**：`vfox use -p` 选中该版本。在 Linux 上，`php` 解析为项目里的 `.vfox/sdks/php/bin/php`，并且 `PHP_VERSION` 与请求的版本匹配。
5. **Linux 上的运行时**：`php -v` 的开头是该发布版本，`php -m` 列出构建启用的模块（见 `tests/e2e/common/common.go` 中的 `LinuxModules`，其中包括镜像里安装了的 gmp 和 sodium），PCRE JIT 已开启（含空格的运行中为 `not compiled in`，即构建时传入了 `--without-pcre-jit`），`PHP_ZTS` 在 `-zts` 的容器中为 1，其他容器中为 0，gd 报告支持 JPEG，`bin/` 旁边有 `conf.d/php.ini`，`composer -V` 能运行；从 PHP 7.4 起不安装 `pear` 和 `pecl`，除非设置了 `PHP_WITH_PEAR`，此时二者都能运行（7.4 之前 `pear version` 能运行）；除非 PHP 版本是 8.4 及以后且未设置 `PHP_WITH_MHASH`，否则 `mhash_count` 函数存在；`vfox list` 显示该版本。
6. **Windows 上的运行时**：同样的版本横幅检查，另外还有：TS 构建的 `PHP_ZTS` 为 1，已加载 `openssl`，PHP 加载的 `php.ini` 就是插件写入的那个，`extension_dir` 是绝对路径，`composer.bat` 能运行。套件以 `VFOX_HOME=C:\vfox home` 运行，这个路径含有空格，所以安装路径的引号处理也会被测试。
7. **Windows 上的 NTS**：在单独的项目中执行 `vfox install php@<version>-nts`，其 `PHP_ZTS` 为 0。此时运行库已经记录在注册表中，所以这次安装的输出中不会再出现该助手脚本。
8. **搜索**：`vfox search php` 列出该版本。列表从网络获取，所以会重试。

在 Linux 上，另外还有一次运行使用含空格的 `VFOX_HOME`（`/root/vfox home`），并且构建时关闭了 PCRE JIT。它执行与其他运行相同的检查，还会检查安装路径是否链接到不含空格的构建目录，以及 `vfox uninstall` 是否同时删除了链接和构建目录。这次运行还会把 PHP 复制到 `/opt/php-system`，卸载 vfox 自己的副本，并检查 `vfox link --detect -y php` 能否链接这份副本、vfox 能否运行它，以及卸载链接后副本是否仍在原处。Windows 套件对每个 PHP 版本做同样的事，使用的是 `C:\php-system` 中的 TS 构建。

在 Linux 上，另外还有一个容器用 mise 安装 PHP 8.3，插件就是当前检出（`mise plugins link --force php /plugin`），然后运行 `vfox link --detect -y php`。它检查 mise 是否创建了链接 `8`，以及 vfox 链接的是否是完整版本的文件夹。

在 Windows 上，另外还有一个容器会先用 Microsoft 的安装程序装上 Visual Studio 2022 的 Visual C++ 运行库（14.44）。更早版本的插件在没有运行库的机器上装的就是这个运行库。PHP 8.6 由 14.51 构建，用它无法启动。这次运行检查：注册表是否用插件所读的 `Installed` 和 `Minor` 值记录了该运行库；`vfox install php@latest` 是否判定它太旧并在其上安装最新版（安装的输出中会显示助手脚本）；之后注册表是否记录了更新的运行库；PHP 能否启动并通过第 6 步的检查。其他运行都从没有运行库开始，所以从不读取已记录的运行库。

在 Windows 上，另外还有一个容器把最新的 PHP 安装到 `C:\José`、`C:\O'Brien`、`C:\a%b` 和 `C:\a^b`。它的控制台代码页是 65001，没有终端的容器只接受这一个代码页。每次安装之后，从另一个文件夹启动的 `php.exe` 都能加载 `openssl` 并运行 Composer。镜像的系统代码页没有 `C:\张伟` 中的字符，所以那里的安装必须失败，并给出指明该文件夹的错误信息。

在 Windows 上，另外还有两个容器不用 vfox，而是用 mise 安装最新的 PHP，插件就是当前检出，用 `mise plugins link php-checkout C:\plugin` 以 `php-checkout` 这个名字链接。不用 `php` 这个名字，因为 mise 内置了一个 `php` 插件，同名文件夹会覆盖它并给出警告：如果 mise 改变了这一点，这些运行可能去测了另一个插件却仍然通过。mise 运行插件所用的 Lua 与 vfox 不同，有三个 bug 只在 mise 下出现，vfox 的运行看不到：Composer 安装器被写成 CRLF 换行，导致 sha384 校验失败；运行库的安装器被 mise 的 `http.get` 按 UTF-8 解码而损坏；以及 `cmd.exe` 无法从含空格的路径启动批处理文件。一个容器没有 Visual C++ 运行库，mise 把文件放在不含空格的文件夹里；另一个容器有 Visual Studio 2022 的运行库（14.44），文件夹含空格。每个容器检查：安装是否运行了助手脚本，注册表随后是否记录了 14.50 或更新的版本（Visual Studio 2026 的运行库），以及 PHP 能否在 `mise exec` 下启动，且 `PHP_ZTS` 为 1、已加载 `openssl`、`php.ini` 是插件写入的那个、`composer` 能运行。安装之后的检查按安装所得的版本号运行，而不是用 `latest`：`mise exec php-checkout@latest` 每次调用都会向插件索取全部发布版本，也就是向 windows.php.net 发请求，而 mise 只给这些请求 3 秒，且不重试。响应慢时，mise 会在 PATH 里没有 PHP 的情况下直接运行命令，于是检查会因为服务器慢而失败，而不是因为插件有问题。下面的 job 也是如此。它们与其他运行共用同一个镜像，所以既不用再下载基础镜像，也不用再构建。

Windows (mise) job 用 `jdx/mise-action` 在 runner 上安装 mise，用版本和 `mise.exe` 的 sha256 固定，并运行两次 `mise-runner.ps1`，一次用不含空格的文件夹，一次用含空格的文件夹。runner 上有 Visual C++ 运行库，所以这个 job 覆盖的是插件在 mise 下的其余部分，它不需要镜像，约一分钟即可完成。这里不缓存任何东西，因为它测试的就是 PHP 的安装。`TestMisePinsAgree` 检查 Linux 和 Windows 镜像以及这个 job 用的是同一个 mise 版本。

## 本地检查

lint、格式和 license 检查在开发容器里运行，命令见[开发](development.md#本地检查)。没有这些工具的主机上，license 检查也可以用容器运行：

```shell
docker run --rm -v "$PWD:/src" ghcr.io/google/addlicense:v1.2.0 -check -f .license.tpl tests/e2e/windows/*.ps1
```

## 已知缺口

- Linux arm64 任务和 Windows 任务只在 CI 中运行。开发容器覆盖的是 Linux amd64，而 Windows 套件需要 Windows 宿主机。
- macOS 任务直接在 runner 上安装 PHP。Test Plugin 任务把构建的选项与 runner 的 Homebrew 对照，Linux 没有 Homebrew，所以这一点只能在 macOS 上覆盖。
- 套件测试的是镜像里的 vfox 发布版本，而不是 `main` 分支。用 mise 的运行以同样的方式固定一个 mise 发布版本，在 Linux 和 Windows 上运行。
