# Changes

[中文](zh-CN/changes.md) | [English](changes.md)

What each release changed. Dates are in UTC: the day each release was published on GitHub. The releases before 0.3.0 are on the [GitHub releases page](https://github.com/version-fox/vfox-php/releases).

## Unreleased

- `vfox link --detect php` finds PHP installed by mise on Windows and respects `MISE_DATA_DIR` on all platforms. Windows NTS builds are linked by release, such as `php@8.3.26-nts` ([#65](https://github.com/version-fox/vfox-php/issues/65)).
- On Linux and macOS, `vfox install php@8.4 --as web` builds the release selected by the plugin and installs it under the copy's name.
- On Linux and macOS, `vfox link --detect php` links the folder of a version that mise installed, such as `installs/php/8.3.26`. Before, it linked mise's `installs/php/8`, which mise moves to the newest 8.x, so the PHP behind the linked version changed ([#64](https://github.com/version-fox/vfox-php/issues/64)).
- On Linux and macOS, PHP 8.1 to 8.4 build on a machine that already has a PHP on `PATH`. `make` used that PHP to write `Zend/zend_vm_opcodes.h` again, and the build stopped with `error: operator '==' has no left operand`. The build now uses the files that the source tarball ships ([#67](https://github.com/version-fox/vfox-php/issues/67)).
- Windows: PHP installs when the path of the install folder has a letter that is not ASCII, an apostrophe, a `%` or a `^`, as in `C:\Users\José` and `C:\Users\O'Brien`. The install failed there with messages that blamed the Visual C++ Redistributable or the Composer download. When the path has a letter that the system code page of Windows does not have, PHP does not find its `php.ini`, and with a `;` or the name of a variable such as `%TEMP%` in the path, it does not start. The install now names the folder in these cases ([#47](https://github.com/version-fox/vfox-php/issues/47)).
- On Linux and macOS, PHP builds when the install path holds an apostrophe, such as a `VFOX_HOME` under `/home/O'Brien`. Before, `./configure` stopped with a syntax error in `config.status`. Such a path is now handled like one with a space: PHP is built in another directory, and the install path links to it ([#53](https://github.com/version-fox/vfox-php/issues/53)).
- Linux: PHP before 7.4 is built with JPEG support in gd. The JPEG headers come with `libgd-dev`, which the build already needs. Since 0.3.3, `imagecreatefromjpeg` and `imagejpeg` were missing there, and the install said nothing ([#50](https://github.com/version-fox/vfox-php/issues/50)).
- On Linux and macOS, PHP builds when the install path holds `$`, a backquote, `"`, `(`, `)`, `&`, `;`, `#`, `\`, `|`, `<`, `>`, `=`, or a pair such as `[b]` or `{a,b}`. Before, the install failed in `make`, and nothing said that the folder name was the cause. Such a path is now handled like one with a space ([#76](https://github.com/version-fox/vfox-php/issues/76)).

## 0.3.5 (2026-12-07)

- Windows: the Composer installer is written to disk as the bytes that were downloaded. It was written in text mode, which turns every LF into CRLF with the Lua that mise runs on Windows, so its sha384 no longer matched and the install stopped with `The Composer installer does not match the sha384 that Composer publishes` ([#41](https://github.com/version-fox/vfox-php/issues/41)).
- Windows: the install adds the Visual C++ v14 Redistributable when the one in the registry is older than the Visual C++ toolset that built `php.exe`, and not only when none is recorded. PHP 8.6 is built with Visual Studio 2026 (toolset 14.51), and the plugin installed the runtime of Visual Studio 2022 (14.44) from `aka.ms/vs/17`, so `php.exe` of PHP 8.6 did not start and `vfox install php@latest` failed with `php.exe does not start`. The plugin now downloads the latest v14 Redistributable from `https://aka.ms/vc14/vc_redist.x64.exe` (`vc_redist.x86.exe` for x86 PHP), which is the link that windows.php.net gives. The toolset is the linker version in the PE header of `php.exe`. When that or the version in the registry cannot be read, the install goes on as before.
- Windows: the installer of the runtime is downloaded with `http.download_file`, which writes the bytes as they arrive. `http.get` returns text, and mise decodes it as UTF-8, which rewrites every byte of an executable that is not valid UTF-8, so the installer could never pass its signature check. A vfox before 0.4.0, which has no `http.download_file`, still uses `http.get`. The message of a failed download now says why it failed.
- Windows: the batch files of the install are started with `call "<path>"`. With mise, a path that holds a space, such as the folder of a user name with a space, kept `cmd.exe` from running them at all, and every install stopped with `php.exe does not start`. vfox (1.0.13 and later) runs a command with `cmd /d /c` and mise with `cmd /s /c "..."`, so a command line that starts with a quote is not read the same way by both.
- Windows: the install fails when `composer.bat` cannot be written, as it does for every other file, and no longer finishes without a `composer` command.
- Development: the Windows E2E installs PHP with mise as well as with vfox, which would have caught the three bugs above that only mise showed. Two more containers install the latest PHP with mise, on a machine with no Visual C++ runtime and on one with the runtime of Visual Studio 2022, and a Windows (mise) job installs it on the runner, with `jdx/mise-action`. The containers share the image of the other runs, so they add about a minute.
- Linux and macOS: the oldest releases of PHP 5.3 to 5.5 (5.3.2 to 5.3.26, 5.4.0 to 5.4.21 and 5.5.0 to 5.5.4) are downloaded from `museum.php.net`. `www.php.net/distributions` does not have them, so `vfox install` failed with a 404 for those 52 versions, which `vfox search` listed. php.net publishes an md5 for these releases and no sha256, and vfox checks the download against it.
- Linux: the build no longer requires the `curl` program. Since the build moved to Lua, Composer's installer is fetched by vfox's HTTP module, so a system without `curl` was refused for nothing.

## 0.3.4 (2026-11-17)

- Linux and macOS: the plugin passes only the configure options that the PHP version being built takes, from PHP 5.3 to 8.5. It used to pass every option to every version. configure ignores an option it does not know, but warns about it, so PHP 8 builds printed warnings for options that PHP 8 no longer has, such as `--enable-wddx`, `--with-xmlrpc` and `--with-mysql`. The extensions that a build gets do not change.
- Linux and macOS: the build no longer passes the options that configure warns about: `--with-pear` from PHP 7.4 and `--with-mhash` from PHP 8.4. PHP 7.4 and later are built without PEAR unless `PHP_WITH_PEAR` is set, so `pear` and `pecl` are not installed by default. PHP 8.4 and later are built without the mhash functions unless `PHP_WITH_MHASH` is set; the `hash_*` functions, which PHP always builds, are not affected. `PHP_WITHOUT_PEAR` applies to PHP 5.3 to 7.3, `PHP_WITH_PEAR` to PHP 7.4 and later, and `PHP_WITH_MHASH` to PHP 8.4 and later.
- Linux and macOS: the build of PHP is written in Lua (`lib/php_build.lua`), and the shell script `bin/install` is removed. The options, the dependency checks, the build and Composer work as before. The Go tests of `bin/install` are replaced by Lua tests: `tests/php_build_test.lua` runs on a fake machine, and `tests/php_build_brew_test.lua` checks the options against Homebrew on macOS.
- macOS: from PHP 7.4, the build passes `--with-libedit` without a directory, since configure finds libedit with pkg-config and PHP 7.4 to 8.5 warn about a directory. PHP 5.3 to 7.3 still take the directory, where configure looks for libedit.
- Windows: the exit status of the Visual C++ Redistributable installer is read from a file that the install writes, because vfox's `os.execute` reports only success or failure. An installer that asks for a restart (exit 3010) no longer fails the install, and the messages for an unsigned installer, one that Windows did not start and a PowerShell failure are shown again.

## 0.3.3 (2026-11-15)

- Development: a dev container, Go E2E suites for Linux and Windows that install PHP with vfox inside containers, lint, format and license-header checks in CI, and documentation in English and Chinese.
- Linux: the plugin checks the build dependencies before it compiles: the compiler, `make`, `autoconf`, `pkg-config` and `curl`, and the libraries that the configure options use. A missing one stops the install at once, and the message names each missing item and its Debian or Ubuntu package. Before, the install failed in configure or make, after a long build. See [platforms](platforms.md#linux).
- The Lua and shell sources carry the Apache-2.0 license header.
- Linux and macOS: PCRE JIT is on by default, as in PHP. `PHP_WITHOUT_PCRE_JIT` turns it off. The variable was tested the wrong way round, so builds had JIT off by default.
- Linux: gmp and sodium are found through the system library cache and their headers, without `locate`. JPEG and PNG come from the system libgd, as the build uses `--with-external-gd`, so the old `--with-jpeg-dir` and `--with-png-dir` options are gone.
- Linux and macOS: the Composer installer is fetched into PHP's `bin` directory, not into the directory the install was started from.
- Linux and macOS: an install path with a space works. PHP is built and installed in a directory without spaces (see [platforms](platforms.md#linux)), and the install path links to it. Before, PHP could not be built into such a path. `vfox uninstall` removes the build directory, through a new `PreUninstall` hook. Configure arguments are passed one by one.
- Windows: install paths with spaces work. The Composer steps quote their paths.
- Windows: the Composer installer is checked against the sha384 that Composer publishes before it runs, as on Linux and macOS.
- Windows: without the Visual C++ runtime, `php.exe` does not start, and the install used to report a sha384 mismatch. Now the install adds the Microsoft Visual C++ 2015-2022 Redistributable when the registry does not record it: it downloads the build from Microsoft, checks that Microsoft signed it, and runs it silently, after Windows asks for permission. Then it runs `php.exe`, and stops if that still does not start. See [platforms](platforms.md#windows).
- Windows: NTS builds whose name carries a rebuild number, such as `8.5.12-1-nts`, are listed and can be installed.
- All platforms: `vfox link --detect php` finds the PHP installs that are already on the machine and links the ones you pick, with a `Detect` hook. It needs vfox 1.1.0 or later. See [installs already on the machine](link.md).
- Linux and macOS: `vfox install php@<version>-zts` builds the thread-safe (ZTS) PHP of a release from its source. A plain version is still the NTS build. PHP 8.0 and later are configured with `--enable-zts`, PHP 5.x and 7.x with `--enable-maintainer-zts`.
- Linux, macOS and Windows: `vfox use` of a line or a major takes the default build of its release, the plain name, as `vfox install` does, and never a `-zts` or `-nts` build. A `-zts` or `-nts` build is selected by naming it.

## 0.3.2 (2026-09-12)

- Optional dependency diagnostics, such as `gmp not found`, are printed to stderr and no longer end up in the configure arguments.

## 0.3.1 (2026-09-12)

- Restored PHP release discovery and platform installation.
- Releases are published by the shared plugin workflow.
- CI initialises vfox before it selects PHP, and it verifies the managed PHP.
- CI no longer keeps an empty legacy config file.

## 0.3.0 (2025-09-29)

- Linux supports the LTS releases.
- Downloads use the redirected URLs.
- Without Homebrew, Linux builds include gmp and sodium when they are found.
- The README was updated.
