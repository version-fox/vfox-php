# Troubleshooting

[中文](zh-CN/troubleshooting.md) | [English](troubleshooting.md)

The messages below come from the plugin, from its build, or from vfox when the plugin fails. Each entry gives what the message means and what to do.

## `vfox requires hook support`

`vfox use -p` writes the project's PHP selection, and it needs vfox to be activated in the shell first. Activate it, then run the command:

```shell
eval "$(vfox activate bash)"          # bash or zsh
Invoke-Expression "$(vfox activate pwsh)"   # PowerShell
```

## `PHP version not found: <version>`

No release matches the version you wrote. Compare it with the list from `vfox search php`. Remember that `-nts` only exists on Windows and `-zts` only on Linux and macOS, and that either suffix needs a full release, such as `8.4.5-zts`, not `8.4-zts`. See [versions and names](versions.md).

## `No PHP releases found for windows/arm64`

PHP publishes no build for this architecture. On Windows on ARM there is nothing to install.

## `Failed to fetch PHP releases from <address>: ...`

The plugin could not read the release list or, when the address ends in `sha256sum.txt`, the checksums of the Windows builds. The address is the one it tried. Open it in a browser, or with `curl`, to see whether it is reachable. Behind a proxy, configure vfox's proxy as you would for any download. If the address answers, retry: a request that fails once often works the second time.

## `No sha256 for <file> in <address>`

On Windows, windows.php.net lists this build as a current release, but its `sha256sum.txt` has no line for it, so the plugin does not install it unchecked. Try again later, or install another version from `vfox search php`.

## `The Composer installer does not match the sha384 that Composer publishes`

The installer that the plugin downloaded is not the one Composer publishes, so the plugin removed it and the install stopped before Composer was installed. Run the install again. If it fails every time, something between you and getcomposer.org is changing the file, such as a proxy that rewrites HTTPS responses. On Windows, this message is only about the download: when `php.exe` cannot start, the install reports that instead, see [Windows](#windows).

## `Failed to install composer.`

The plugin could not run Composer's installer with the PHP that it had just installed. Check that PHP runs on its own (`php -v`), and that getcomposer.org is reachable. Then install again.

## Linux and macOS

### `Failed to remove the PHP build behind <path>`

`vfox uninstall` could not remove the build directory that the install path links to. The build directory is `builds/<checksum>` under the first of `$XDG_DATA_HOME/vfox-php`, `~/.local/share/vfox-php` and `/var/tmp/vfox-php-<uid>` that is set and has no space or apostrophe. Check the permissions of that directory, remove it by hand, and run the uninstall again. See [platforms](platforms.md#linux).

### `links to <target>, which is not a vfox-php build directory`

The install path is a link, but to a directory that the plugin did not make, so `vfox uninstall` leaves that directory alone and stops. Check the link with `ls -l`, and remove the link by hand if it is not wanted.

### `Compilation Failure: <command> did not succeed.`

A step of the build failed. The message names the command, which is `./buildconf --force`, `./configure` with its options, `make PHP=` or `make install PHP=`, and the output above the message says why. On Linux, a missing package usually stops the install earlier, with `ERROR: PHP cannot be built, because these build dependencies are missing`, so the build does not get this far.

### `gmp not found, not including in installation`

Information only. GMP is optional, so the build continues without it. To enable it, install `gmp` with Homebrew on macOS, or `libgmp-dev` on Debian and Ubuntu, and install again. The same holds for `sodium not found, not including in installation`, which is printed for PHP 7.2 and later: the packages are `libsodium` and `libsodium-dev`.

## Linux

### `ERROR: PHP cannot be built, because these build dependencies are missing`

The plugin found tools or libraries that the build needs and the system does not have. It stopped before it moved the source or compiled anything. The lines under the message name each missing item, and the `sudo apt-get install` line names the Debian or Ubuntu packages that provide them. Install those packages and run `vfox install` again. On other systems, install the equivalent packages. The full list is in [platforms](platforms.md#linux).

## macOS

### `ERROR: Please install homebrew for OSX`

The build uses Homebrew for the libraries. Install it, then the formulae in [platforms](platforms.md#macos).

### `ERROR: PHP 8.0.30 requires openssl@1.1`

PHP 8.0 and older are built against OpenSSL 1.1 (`openssl@1.1`), which Homebrew no longer supplies through its normal formulae. Install a compatible OpenSSL 1.1, or set `PHP_CONFIGURE_OPTIONS` with the path to one. See [platforms](platforms.md#openssl).

## Windows

### `The Visual C++ Redistributable is not installed, and it could not be downloaded`

The plugin downloads the Microsoft Visual C++ v14 Redistributable from aka.ms when the registry does not record it. The download failed, so the install stopped before it wrote anything. The reason is in brackets after the address. Check the connection and any proxy, then install again. To install the build yourself, use the x64 build from [Microsoft](https://aka.ms/vc14/vc_redist.x64.exe), or `vc_redist.x86.exe` for x86 PHP, then install PHP again. The message names the build for your PHP.

### `The Visual C++ Redistributable is older than this PHP needs`

The registry records a runtime, but it is older than the Visual C++ toolset that built this PHP. PHP 8.6, for instance, needs 14.51 or later, and the runtime of Visual Studio 2022 is 14.44. The plugin tried to install the latest one and could not download it. The rest is as above: the install stopped before it wrote anything, so check the connection and any proxy and install again, or install the build yourself from the link in the message.

### `Windows did not start the Visual C++ Redistributable installer`

The installer needs administrator rights, so Windows asks for permission. If the prompt was declined, or Windows does not allow the elevation, install again and allow the prompt. You can also install the build yourself, as above.

### `PowerShell could not check or start the Visual C++ Redistributable installer`

Windows PowerShell failed before it could check or run the installer, so the plugin did not install the runtime, and the install stopped before it wrote `php.ini` or Composer. Install the build yourself from the link in the message, then install PHP again.

### `The Visual C++ Redistributable installer exited with code`

The installer ran and failed with that exit code. Install the build yourself from the link in the message, then install PHP again.

### `is not signed by Microsoft, so it was not run`

The downloaded file is not signed by Microsoft, so the plugin did not run it. A proxy or security software that rewrites HTTPS responses can cause this. Install the build yourself from the link in the message. If the message comes back, check the proxy.

### `php.exe does not start`

The runtime is recorded, or was just installed, but `php.exe` still does not start. Restart Windows and install PHP again. If it still fails, install the latest Redistributable from [Microsoft](https://aka.ms/vc14/vc_redist.x64.exe) (`vc_redist.x86.exe` for x86 PHP), or repair it from Apps & Features (the x64 or x86 entry), then install PHP again.

### `PHP cannot load its php.ini and extensions from <path>`

The path of the install folder probably has a letter that the system code page of Windows does not have, such as `张伟` on an English Windows. PHP does not find the `php.ini` in such a folder. Give vfox a folder for its SDKs whose path has only ASCII letters, and install PHP again:

```shell
vfox config storage.sdkPath "C:\vfox-sdks"
```

With mise, set `MISE_DATA_DIR` to such a folder instead.

### `PHP does not start from <path>`

The path of the install folder holds a `;`, or the name of a variable between two `%`, such as `%TEMP%`. `php.exe` does not find its own DLL in a folder with a `;`, and `cmd.exe` replaces the variable. Give vfox a folder without them, as above, and install PHP again.

### `The code execution cannot proceed because VCRUNTIME140.dll was not found`

Windows shows this when you start `php.exe` yourself and the Visual C++ Redistributable is missing for that PHP. Install the x64 build from [Microsoft](https://aka.ms/vc14/vc_redist.x64.exe), or `vc_redist.x86.exe` for x86 PHP, and run PHP again. The plugin installs the Redistributable during `vfox install`.

## Linking an install that is already on the machine

### `vfox link --detect` finds no PHP

The plugin looks in the usual places, which [installs already on the machine](link.md) lists. A PHP in a folder that the system shares with other software is skipped on purpose: a distribution's PHP under `/usr/bin`, for example, would link the whole system. Link such an install by hand, with `vfox link php@<version> <folder that holds bin>`.

## Other

### Something else went wrong during an install

Run the install with `vfox --debug install php@<version>`. vfox then prints what it asks the plugin and what the plugin answers. Include the output when you report a problem: see [the issue tracker](https://github.com/version-fox/vfox-php/issues).
