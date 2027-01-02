# Platforms

[中文](zh-CN/platforms.md) | [English](platforms.md)

The plugin does one of two things, depending on the system: it compiles PHP from the source release, or it downloads a prebuilt build.

| System | Architectures | What vfox installs |
| --- | --- | --- |
| Linux | amd64 and arm64, both run in CI | the source release, compiled by the plugin |
| macOS | the same source build; CI's macOS job runs on `macos-latest` | the source release, compiled by the plugin |
| Windows | x64 (amd64) and x86 (386) | the prebuilt TS or NTS build from windows.php.net |
| Windows on ARM | none | nothing: PHP publishes no ARM64 build, and the plugin reports `No PHP releases found for windows/arm64` |

## Linux

The plugin compiles PHP. It needs a compiler and the development libraries below. This is the list the E2E image installs on Ubuntu 26.04:

```shell
sudo apt-get install --assume-yes autoconf bison build-essential ca-certificates curl gettext git \
    libcurl4-openssl-dev libedit-dev libgd-dev libicu-dev libjpeg-dev libonig-dev libpng-dev libpq-dev \
    libreadline-dev libsqlite3-dev libssl-dev libxml2-dev libxslt-dev libzip-dev openssl pkg-config \
    re2c zip zlib1g-dev libgmp-dev libsodium-dev
```

Before it compiles anything, the plugin checks the build dependencies on the system: the compiler, `make`, `autoconf` and `pkg-config`, and the libraries that the configure options use. A missing one stops the install at once. The message lists each missing item with the Debian or Ubuntu package that provides it:

```text
ERROR: PHP cannot be built, because these build dependencies are missing. Nothing was compiled:
  - libzip: --with-zip
Install them and run vfox install again. The packages are named for Debian and Ubuntu:
  sudo apt-get install --assume-yes libzip-dev
```

`bison` and `re2c` are not checked. The release tarball ships the generated parser and scanner, so only a git checkout needs them. The platform requirements, for OpenSSL, readline, gettext and xsl, are checked only when `PHP_CONFIGURE_OPTIONS` is not set, because the platform options are used only then.

An install path may hold a space or an apostrophe, such as a `VFOX_HOME` under `/home/John Doe` or `/home/O'Brien`, or one of the characters that the shell or `make` reads as syntax: `$`, a backquote, `"`, `(`, `)`, `&`, `;`, `#`, `\`, `|`, `<`, `>`, `=`, or a pair such as `[b]` or `{a,b}`. A `;` needs vfox 1.1.1 or later: vfox 1.1.0 does not load a plugin from such a path. PHP's build does not quote its paths, so PHP cannot be built or installed under such a path. The plugin therefore builds PHP in a directory without any of these characters, and the install path becomes a link to it. The build directory is `builds/<checksum>` under the first of these that is set and has none of them: `$XDG_DATA_HOME/vfox-php`, then `~/.local/share/vfox-php`, then `/var/tmp/vfox-php-<uid>`. The checksum comes from the install path, so two `VFOX_HOME`s never share one. `vfox uninstall` removes the link, and the build directory with it. That needs vfox 0.4.0 or later, which passes the install path to the `PreUninstall` hook. Older vfox has no such hook, so remove the build directory by hand.

From PHP 7.4, JPEG and PNG support come from the system libgd (`libgd-dev`), because the build uses `--with-external-gd`. The E2E suite checks that gd reports JPEG support.

Before PHP 7.4, the build uses the gd that PHP ships. It has PNG support, and JPEG support when the JPEG library and its header are installed. On Debian and Ubuntu they come with `libgd-dev`, which every build needs. On a system without them, the build prints `jpeg not found, not including in installation` and carries on. FreeType (`imagettftext`) is not built in for these versions: their configure looks for it with `freetype-config`, which current distributions no longer provide.

gmp and sodium are optional. The plugin enables each one when its library and its header are installed, and checks both: the library with `ldconfig`, the header with the compiler. Without them, the build prints `gmp not found, not including in installation` (or the sodium line) and carries on. The `libgmp-dev` and `libsodium-dev` packages in the list above provide them. PHP before 7.2 has no sodium extension, so the plugin does not look for it there.

## macOS

As on Linux, an install path with a space, an apostrophe or a character of the shell is built in a directory without them; see [Linux](#linux). The build uses Homebrew. Without it, the build stops with `ERROR: Please install homebrew for OSX`. Install these formulae:

```shell
brew install autoconf automake bison freetype gd gettext icu4c krb5 libedit libiconv libjpeg libpng libxml2 libxslt libzip oniguruma openssl@3 pkg-config re2c zlib
```

Two optional formulae add extensions when they are installed: `brew install gmp libsodium`. The plugin passes `--with-gmp` and `--with-sodium` for them, and `--with-sodium` only from PHP 7.2, the first version that has the extension. When one is missing, the build prints `gmp not found, not including in installation` (or the sodium line) and carries on. ImageMagick does not add an extension: the plugin has no option for it.

### OpenSSL

PHP 8.1 and newer build against `openssl@3`. Older versions, PHP 5.x, 7.x and 8.0, build against `openssl@1.1`, which Homebrew no longer supplies through its normal formulae. For those versions the build stops with `ERROR: PHP 8.0.30 requires openssl@1.1; install a compatible dependency before building.` Install a compatible OpenSSL 1.1, or see the [PHP OpenSSL requirements](https://www.php.net/manual/en/openssl.requirements.php). With the default options, an old PHP never picks OpenSSL 3 silently, and the build never leaves OpenSSL out.

If you set `PHP_CONFIGURE_OPTIONS`, the plugin does not choose the OpenSSL path for you. See [build options](configuration.md).

## Windows

Windows needs no compiler. The builds load the Microsoft Visual C++ v14 Redistributable (2015-2026), and the install adds it when it is missing or too old. The plugin unpacks the build from windows.php.net and then:

- installs the Redistributable when the registry does not record it, or records one that is older than the Visual C++ toolset that built `php.exe`. PHP 8.6 is built with Visual Studio 2026, so it needs the runtime of 14.51 or later, and the runtime of Visual Studio 2022 (14.44) is too old for it. The plugin downloads the latest x64 build from [Microsoft](https://aka.ms/vc14/vc_redist.x64.exe), or the x86 build (`vc_redist.x86.exe`) for x86 PHP, checks that Microsoft signed it, and runs it silently. The installer needs administrator rights, so Windows asks for permission first. If the download or the install fails, the install stops and names the link to install the build yourself;
- runs `php.exe` once. If it does not start, the install stops there and says how to repair the Redistributable, before it writes `php.ini` or downloads Composer;
- writes `php.ini` next to `php.exe`, from `php.ini-development`. It sets `extension_dir` to the absolute `ext` folder, or to `ext` when the install path has a letter that is not ASCII, and enables `openssl`, so Composer can fetch packages over HTTPS;
- downloads Composer's installer from getcomposer.org and checks it against the sha384 that Composer publishes. If they differ, the install stops and Composer is not installed. The check is made by PHP, which is already in place at that point;
- runs the installer with `php.exe`, and writes a `composer.bat` next to it.

Install paths may hold spaces, as a Windows user profile often does. The plugin quotes them: CI installs into `C:\vfox home`.

They may also hold letters that are not ASCII, apostrophes, `%` and `^`, as in `C:\Users\José` and `C:\Users\O'Brien`. The system code page of Windows must have the letters: on an English Windows, `C:\Users\José` works and `C:\Users\张伟` does not, because PHP does not find the `php.ini` in that folder. The install then stops and names the folder, see [troubleshooting](troubleshooting.md#php-cannot-load-its-phpini-and-extensions-from-path). A `;` or the name of a variable between two `%`, such as `%TEMP%`, does not work in the path. The install [names the folder](troubleshooting.md#php-does-not-start-from-path) there too.

If you start `php.exe` yourself and Windows reports that `VCRUNTIME140.dll` was not found, the Redistributable is missing for that PHP. Install the build named above, then run `php.exe` again.

## Composer

Every install gets Composer: `composer` on Linux and macOS, and `composer.bat` on Windows. The plugin installs it as part of the install, so `composer -V` works once PHP is selected.
