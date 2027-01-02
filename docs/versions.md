# Versions and names

[中文](zh-CN/versions.md) | [English](versions.md)

A version is what you write after `php@`. These are the forms the plugin accepts:

| You write | vfox installs | Where |
| --- | --- | --- |
| `latest` | the newest release | every platform |
| `8` | the newest 8.x.y | every platform |
| `8.4` | the newest 8.4.x | every platform |
| `8.4.5` | exactly 8.4.5 | every platform |
| `8.4.5-nts` | the NTS build of 8.4.5 | Windows only |
| `8.4.5-zts` | the thread-safe (ZTS) build of 8.4.5 | Linux and macOS only |

```shell
vfox install php@latest
vfox install php@8.4
vfox install php@8.4.5
vfox install php@8.4.5-nts
vfox install php@8.4.5-zts
```

## How a version is matched

The plugin sorts the releases newest first and takes the first one that matches:

1. A release that equals the version, `-nts` suffix included. An exact match always wins.
2. Otherwise the first release whose version starts with the version and a dot. So `8.4` takes the newest `8.4.x`, and `8` takes the newest `8.x.y`.

On Windows, a release that has both a TS and an NTS build lists the TS build first. So a line such as `8.4` picks the TS build, and only an explicit `-nts` picks NTS. `latest` is also the TS build.

On Linux and macOS, a plain version is the NTS build, and `-zts` builds the same release as a thread-safe PHP.

A version with a suffix other than `-nts` or `-zts` does not match, and neither does a line with a suffix: `8.4-nts` and `8.4-zts` are not versions. `-nts` is only a Windows release and `-zts` only a Linux and macOS build, so `8.4.5-nts` on Linux and macOS, and `8.4.5-zts` on Windows, are reported as not found.

## Where the lists come from

- **Linux and macOS:** the release index of php.net, for PHP 8, 7 and 5. Each release from 5.3.2 on counts when it has a source tarball. The tarball comes from `www.php.net/distributions` with a sha256 from php.net, and vfox checks the download against it. The oldest releases of PHP 5.3 to 5.5 (5.3.2 to 5.3.26, 5.4.0 to 5.4.21 and 5.5.0 to 5.5.4) are only on `museum.php.net`, and php.net publishes an md5 for them instead of a sha256, which vfox checks. A `-zts` build is made from that tarball, so the list does not show it on its own.
- **Windows:** the builds on windows.php.net for your architecture: the current releases and the archive. Only x64 and x86 builds exist. Each release has a TS build and an NTS build.

## Searching

`vfox search php` lists the releases, newest first:

```text
Available versions:
 - 8.5.12
 - 8.5.11
```

If the list cannot be fetched, the plugin reports the address it tried. It does not return an empty list. Look at [troubleshooting](troubleshooting.md) for the message.

## Installed names

vfox names an installed PHP after its release: `8.5.12`, `8.5.12-nts` for an NTS build on Windows, or `8.5.12-zts` for a thread-safe build on Linux and macOS. `vfox list php` shows the installed names, and `vfox use php@8.5.12` takes the same names.

## Using an installed PHP

A line or a major given to `vfox use` takes the newest installed build of the default type, which is the plain name: the NTS build on Linux and macOS, the TS build on Windows. So `vfox use php@8.4` does not select a `-zts` or `-nts` build of 8.4, even one that is installed and newer. To select one, name it: `vfox use php@8.4.5-zts`. A version that is not installed is reported as not installed, and `vfox use` does not take a build of another type instead.

## `.php-version` files

vfox 0.4.0 and later read the `.php-version` file of a project, which `phpenv local` writes. Releases before 0.7.1 have version files turned off: run `vfox config legacyVersionFile.enable true` there first. The first word of the first line that is not blank counts, as in phpenv:

| The file says | vfox selects |
| --- | --- |
| `8.4.14`, or a name such as `8.4.14-zts` | that installed PHP |
| `8` or `8.4` | the newest installed build of the default type, as `vfox use` does |
| `system`, or a version that is not installed | nothing |

vfox does not install the version for you: run `vfox install php@8.4` first. A `.vfox.toml` in the same folder comes before the `.php-version`.

With `vfox config legacyVersionFile.strategy latest_installed`, a version that is not installed selects the newest installed plain build instead. This needs vfox 0.7.0 or later: older releases do not pass the strategy to the plugin. `latest_available` does the same as the default, `specified`: the plugin does not fetch the release list at the prompt. `vfox config legacyVersionFile.enable false` turns the version files off.

mise reads the file through the plugin too, once `idiomatic_version_file_enable_tools` lists the name that the plugin is installed under. Installed as `php`, in place of mise's own `php`, it needs `mise settings add idiomatic_version_file_enable_tools php`; installed as `vfox-php`, it needs `vfox-php` there. The plugin hands it the version as written, and mise matches it against the PHP versions that it has installed.

## Errors

- `PHP version not found: 8.4.9`: no release matches. Check the spelling against `vfox search php`.
- `No PHP releases found for windows/arm64`: PHP publishes no build for that architecture.
