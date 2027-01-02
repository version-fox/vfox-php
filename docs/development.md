# Development

[中文](zh-CN/development.md) | [English](development.md)

## Layout

```
metadata.lua            plugin name, version, homepage, notes and the minimum vfox version
hooks/available.lua     vfox search: the list of releases
hooks/pre_install.lua   vfox install: choose the release, return its URL, name and checksum; an archived Windows build has no checksum
hooks/post_install.lua  after the download: compile PHP on Linux and macOS; on Windows, install the Visual C++ runtime when it is missing or too old, write php.ini and install Composer
hooks/env_keys.lua      PATH of the selected PHP
hooks/pre_use.lua       vfox use: the installed PHP that a version names; a line takes its default build
hooks/detect.lua        vfox link --detect php: finds the PHP installs already on the machine
hooks/pre_uninstall.lua vfox uninstall: removes the build behind an install path that holds a space or an apostrophe
lib/detect_php.lua      where PHP installs are looked for, and how they are named
lib/releases.lua        the release lists and their URLs: php.net on Linux and macOS, windows.php.net on Windows
lib/constants.lua       URL constants that nothing loads
lib/util.lua            version comparison and file helpers
lib/php_build.lua       builds PHP and installs Composer on Linux and macOS
tests/*_test.lua        offline hook and build tests, run by `go test` in tests/e2e
tests/e2e/              the container suites and the Go checks of the repository, see e2e.md
Injection.lua           type hints for what vfox injects; never loaded
.devcontainer/          the dev container
.github/workflows/      CI
docs/, README*.md       the documentation; the Chinese pages are in docs/zh-CN/ and README_CN.md
```

vfox loads `metadata.lua`, calls a hook when a command needs it, and puts `PLUGIN` and `RUNTIME` (`osType`, `archType`, `version`, `pluginDirPath`) in scope. `osType` and `archType` are Go's `GOOS` and `GOARCH` of the vfox binary.

## What runs for a command

| You run | Hook | What it does |
| --- | --- | --- |
| `vfox search php` | `Available` | lists the releases, from `lib/releases.lua` |
| `vfox install php@8.4` | `PreInstall` | resolves the version; returns the URL, the install name and the checksum: the sha256, or the md5 for the oldest source releases; an archived Windows build has none |
| (after the download) | `PostInstall` | Linux and macOS: builds PHP with `lib/php_build.lua`; Windows: installs the Visual C++ runtime when the registry does not record it or records one older than `php.exe` needs, writes `php.ini` and installs Composer |
| `vfox use php@8.4` | `PreUse` | the installed name that the version selects, from `hooks/pre_use.lua`; a line takes its default build |
| `vfox use php@8.4` | `EnvKeys` | sets `PATH` to the `bin` folder of the install; on Windows, to the install folder itself |
| `vfox info php` | none | vfox prints the notes from `metadata.lua`, which link the README |
| `vfox link --detect php` | `Detect` | lists the PHP installs already on the machine, from `lib/detect_php.lua`; linking one leaves it where it is |
| `vfox uninstall php@8.4` | `PreUninstall` | Linux and macOS: removes the build directory that an install path with a space or an apostrophe links to, with `lib/php_build.lua`; Windows: nothing |

## Contracts that cost time to find

- `PreInstall` returns `version`, which becomes the install's name, and `url`. On Linux and macOS it also returns `sha256`, and vfox checks the download against it. The oldest releases of PHP 5.3 to 5.5 are the exception: php.net lists an md5 for them and no sha256, and only `museum.php.net` has them, so `lib/releases.lua` returns their `md5` and a `museum.php.net` URL. It also puts the resolved release, including any `-zts` suffix, in `note` for the source build. Windows builds have no source-build note.
- On Windows, `PreInstall` reads the `sha256` of the chosen build from `https://windows.php.net/downloads/releases/sha256sum.txt`, and returns the 64 digits alone, since vfox compares the string it is given. The file covers the current releases. The archive has no such file, so an archived build has no checksum and vfox prints `Checksum is not provided`. When the file cannot be fetched, or has no line for a current build, the install fails: it does not go on unchecked. `Available` does not read the file, so `vfox search` makes no request for it.
- `PostInstall` reads `ctx.sdkInfo['php']`, for its `path`. On Linux and macOS it takes a non-empty string `note` as the source release, falling back to `version` when the note is absent or empty. A name supplied with `vfox install --as` becomes the copy's `version`, so the note preserves the source release. `CompileInstallPHP` takes the `x.y.z` release, and `-zts` on the release asks for a thread-safe build (`php_build.install` with `zts` set). Anything else fails.
- An unknown version is refused by name: `PHP version not found: <version>`. The E2E suites check that message.
- `lib/releases.lua` fails with `No PHP releases found for <os>/<arch>` when a platform has no builds, which is how Windows on ARM reports itself.
- The Windows list has a TS and an NTS entry for each release. The TS entry sorts first, which is why a line picks TS and `latest` is TS.
- On Windows, vfox 1.0.13 and later hand `os.execute` and `io.popen` commands to `cmd /d /c <command>`, and mise hands them to `cmd /s /c "<command>"`. `cmd.exe` takes the first and the last quote off a line that starts with a quote, so the two read such a line differently. Start a batch file with `@"<batch file>"`, never with the quoted path alone. Measured on Windows with vfox 1.1.0 and mise 2026.12.4: `""<path>""` fails under mise when the path holds a space (`'""C:\dir' is not recognized`), and when it does not, the batch file runs with a wrong `%~dp0`; `"<path>"` fails under vfox when the path holds parentheses or an `&`; `call "<path>"` ran the batch file under both and brought its exit status back, but it doubles every `^` of the path, so it does not find a folder such as `a^b`. `@"<path>"` does the same without that.
- mise's `http.get` returns the body as text, decoded as UTF-8, which rewrites every byte that is not valid UTF-8. Fetch an executable with `http.download_file`, which writes the bytes as they arrive: vfox returns the reason a download failed, and mise raises it. mise's Lua on Windows also opens a file in text mode unless its mode holds a `b`, which turns every LF into CRLF. A file that must reach the disk as it was downloaded, such as the Composer installer that PHP hashes, is written with `util.write_binary_file`. The batch files are text, and a text-mode write is what they should get: `cmd.exe` reads CRLF.
- `PreUse` returns the installed name, or the version as typed when nothing installed matches. Returning nil would leave the choice to vfox's prefix match over all installed names, which would take a `-zts` build for `8.4`.

## Tests

`go test -short ./...` in `tests/e2e` runs every unit test: the Go checks, the documentation checks, and the Lua tests in `tests/*_test.lua`. Each Lua file is a subtest of `TestLua` in `tests/e2e/lua`, and runs in its own gopher-lua state, the interpreter that vfox runs the plugin with. A new `*_test.lua` file is picked up with no change to any code or workflow. The Test Plugin workflow runs the same command on Ubuntu and on macOS. On macOS, `php_build_brew_test.lua` checks the options against the Homebrew of that Mac, and on other systems it does nothing. You can run the tests the same way:

```shell
cd tests/e2e
go test -short -count=1 -v ./...                                # every unit test
go test -short -count=1 -v -run 'TestLua/hooks_test.lua' ./lua  # one Lua file
```

`hooks_test.lua` replaces the HTTP client and the JSON and HTML modules, then checks what the hooks return, including the Windows release list with its NTS builds, the sha256 of a current Windows build and the cases where there is none, the museum address of the oldest source releases, and what `PreUse` picks among the installed names. `windows_test.lua` checks the Windows install: the runtime (the registry query and the version it records, the toolset that built `php.exe`, the download, the signature check of the installer, its exit codes, and the x86 record), the php.ini, the Composer installer, which must reach the disk as the bytes that were downloaded even where a file translates line breaks as Windows does, and its sha384 check, the quoting of paths that hold spaces, and install paths with letters that are not ASCII, an apostrophe, a `%` or a `^`, and the folders that PHP cannot use. `post_install_test.lua` checks the Linux and macOS compile step: what it asks the build for, and the versions it refuses. `pre_uninstall_test.lua` checks the step that removes a PHP build. `php_build_test.lua` checks the build on a fake machine: the options of each PHP version, the macOS formulae and the OpenSSL that it picks, the Linux build dependencies and the packages that provide them, the build directory of an install path with a space or an apostrophe, the steps of a build and the removal of a failed one, and Composer. The fake machine answers the commands that check it, and records the commands that build PHP. `php_build_brew_test.lua` checks the options against the Homebrew of a Mac, and does nothing on other systems. `detect_test.lua` checks which PHP installs on the machine are found, how they are named, and which are left alone: shared system folders, shims, vfox's own installs, and a PHP that does not answer `php -v`. The container suites are described in [E2E tests](e2e.md).

## Local checks

These are the checks CI runs. The dev container carries the pinned versions; elsewhere, install the same ones:

```shell
stylua --check .                                # Lua formatting (stylua 2.5.2); `stylua .` formats
lua-language-server --check . --checklevel=Warning
cd tests/e2e
gofmt -l .                                      # prints nothing when formatted
go vet ./...
go test -short ./...                            # unit tests: Go, the documentation checks and the Lua tests
cd ../..
actionlint                                      # the workflows (actionlint 1.7.12)
license-eye header check                        # license headers (SkyWalking Eyes 0.9.0)
addlicense -check -f .license.tpl tests/e2e/windows/*.ps1
```

`go test -short` checks the documentation as well: both folders have the same pages, each page links to its other language, and every relative link points at a file that exists. It also checks that the notes `vfox info php` prints link the README.

## Releasing

Maintainers publish from **Actions → Plugin → Run workflow** on the default branch, entering a stable plugin version without the `v` prefix. The shared workflow updates `metadata.lua`, creates the version commit and tag, and publishes the ZIP and the manifest in this repository. No local tag or extra release token is needed. Pull requests run the checks only.

Pushing a version tag publishes too, when `PLUGIN.version` already matches the tag. If publication fails, re-run the failed job to resume it.

The workflow follows the shared `@v1` release tool, and updating that tool does not release this plugin. The [shared workflow documentation](https://github.com/version-fox/plugin-manifest-action) has the package contract and the requirements of a first rollout.

## Writing the docs

English pages are in `docs/`, the Chinese ones in `docs/zh-CN/` under the same names, and the Chinese README is `README_CN.md`. Each page starts with a line that links to the other language. A new page goes into the Documentation list of both READMEs. The notes that `vfox info php` prints link to `README.md`, so the README keeps the links those notes need. Run `go test -short ./...` after you change the docs.
