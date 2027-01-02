# 版本与命名

[中文](versions.md) | [English](../versions.md)

版本就是 `php@` 后面写的内容。插件接受以下几种形式：

| 写法 | vfox 安装的版本 | 适用范围 |
| --- | --- | --- |
| `latest` | 最新的发布版本 | 所有平台 |
| `8` | 最新的 8.x.y | 所有平台 |
| `8.4` | 最新的 8.4.x | 所有平台 |
| `8.4.5` | 精确的 8.4.5 | 所有平台 |
| `8.4.5-nts` | 8.4.5 的 NTS 版本 | 仅 Windows |
| `8.4.5-zts` | 8.4.5 的 ZTS（线程安全）版本 | 仅 Linux 和 macOS |

```shell
vfox install php@latest
vfox install php@8.4
vfox install php@8.4.5
vfox install php@8.4.5-nts
vfox install php@8.4.5-zts
```

## 版本如何匹配

插件把版本列表按从新到旧排序，然后取第一个匹配的：

1. 与版本相等的发布版本，包括 `-nts` 后缀。精确匹配总是优先。
2. 否则取第一个以“版本号加一个点”开头的发布版本。所以 `8.4` 取最新的 `8.4.x`，`8` 取最新的 `8.x.y`。

在 Windows 上，同一个发布版本如果同时有 TS 和 NTS 构建，TS 排在前面。所以 `8.4` 这样的版本系列选的是 TS 构建，只有明确写 `-nts` 才会选 NTS。`latest` 同样是 TS 构建。

在 Linux 和 macOS 上，不带后缀的版本是 NTS 构建，`-zts` 则把同一个发布版本构建为线程安全的 PHP。

除 `-nts` 和 `-zts` 以外的后缀都不会匹配，带后缀的版本系列也不匹配：`8.4-nts` 和 `8.4-zts` 都不是版本。`-nts` 只是 Windows 上的发布版本，`-zts` 只是 Linux 和 macOS 上的构建，所以在 Linux 和 macOS 上写 `8.4.5-nts`、在 Windows 上写 `8.4.5-zts`，都会提示找不到。

## 列表来自哪里

- **Linux 和 macOS**：php.net 的发布索引，覆盖 PHP 8、7 和 5。从 5.3.2 起，带源码压缩包的发布版本都会列出。压缩包从 `www.php.net/distributions` 下载，附带 php.net 给出的 sha256，vfox 用它校验下载的文件。PHP 5.3 到 5.5 中最旧的发布版本（5.3.2 到 5.3.26、5.4.0 到 5.4.21 以及 5.5.0 到 5.5.4）只在 `museum.php.net` 上有，php.net 为它们公布的是 md5 而不是 sha256，vfox 校验的就是 md5。`-zts` 构建用同一个压缩包编译，所以不会单独列出。
- **Windows**：windows.php.net 上你所用架构的构建，包括当前发布版本和存档。只有 x64 和 x86 构建。每个发布版本都有 TS 构建和 NTS 构建。对于当前发布版本，vfox 用 windows.php.net 在 `sha256sum.txt` 中公布的 sha256 校验下载的文件；读不到这个 sha256 时，安装会停止。windows.php.net 没有为存档公布 sha256，所以 `8.5.12` 这样较旧的发布版本安装时不经校验，vfox 会打印 `Checksum is not provided`。

## 搜索

`vfox search php` 按从新到旧列出发布版本：

```text
Available versions:
 - 8.5.12
 - 8.5.11
```

如果列表获取失败，插件会报出它尝试访问的地址，而不是返回一个空列表。对应的提示见[问题排查](troubleshooting.md)。

## 安装后的名字

vfox 用发布版本给已安装的 PHP 命名：`8.5.12`，Windows 上的 NTS 构建是 `8.5.12-nts`，Linux 和 macOS 上的线程安全构建是 `8.5.12-zts`。`vfox list php` 显示已安装的名字，`vfox use php@8.5.12` 使用的也是同样的名字。

## 使用已安装的 PHP

`vfox use` 给出的版本系列或主版本，选的是已安装的、默认类型中最新的构建，即不带后缀的名字：在 Linux 和 macOS 上是 NTS 构建，在 Windows 上是 TS 构建。所以即使装了更新的 8.4 的 `-zts` 或 `-nts` 构建，`vfox use php@8.4` 也不会选它。要选它，就把名字写出来，如 `vfox use php@8.4.5-zts`。未安装的版本会提示未安装，`vfox use` 不会改用其他类型的构建。

## 错误

- `PHP version not found: 8.4.9`：没有匹配的发布版本。请对照 `vfox search php` 检查拼写。
- `No PHP releases found for windows/arm64`：PHP 没有为该架构发布构建。
