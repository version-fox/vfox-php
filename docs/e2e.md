# E2E tests

[中文](zh-CN/e2e.md) | [English](e2e.md)

The end-to-end suites install PHP with vfox inside containers, and check what a user would check. They are Go tests in `tests/e2e`: `linux` and `windows` each run one container per PHP version, and `common` holds what the two share. The Linux suite runs one more container, for `8.3.12-zts`, the thread-safe build, which Windows does not have. In that container, `vfox use` of the line `8.3` must fail as not installed, so the line does not take the thread-safe build. That container also has Ubuntu's `php-cli` installed before the build, so it checks that PHP builds on a machine that already has PHP on `PATH`. One more container installs PHP with mise, for `vfox link --detect`.

The offline Lua tests, including those of the build, run in the Test Plugin workflow, described in [development](development.md).

## Where they run

| Platform | Runner | How |
| --- | --- | --- |
| Linux amd64 | `ubuntu-latest` | Go test, on the runner's Docker |
| Linux arm64 | `ubuntu-26.04-arm` | the same |
| Windows x64 | `windows-latest` | Go test, on the runner's Docker in Windows-container mode |
| Windows x64, mise | `windows-latest` | no containers: the workflow installs mise with `jdx/mise-action`, and `tests/e2e/windows/mise-runner.ps1` installs PHP with it |
| macOS | `macos-latest` | no containers: the workflow installs PHP on the runner |

The E2E workflow runs on pull requests, on pushes to `main`, once a week and on demand.

## Dev container

`.devcontainer/` opens a Linux environment with the pinned tools: Go 1.27.1, the Docker CLI, stylua 2.5.2, lua-language-server 3.19.1, vfox 1.1.0 (checked against its sha256), license-eye 0.9.0, addlicense 1.2.0, actionlint 1.7.12, and the packages a PHP build needs. The host's Docker socket is mounted, so the suites start their containers on the host's daemon, Docker-out-of-Docker.

Open it with any Dev Containers tool: **Dev Containers: Reopen in Container** in VS Code, or the CLI:

```shell
devcontainer up --workspace-folder .
devcontainer exec --workspace-folder . bash
```

Rootless Docker users export `DOCKER_SOCK="$XDG_RUNTIME_DIR/docker.sock"` on the host before they open the container.

`TESTCONTAINERS_RYUK_DISABLED=true` is preset. Ryuk publishes a port on the host daemon and waits for the suite to dial it back, which a Docker-out-of-Docker container cannot do, so the suites terminate every container themselves.

There is no dev container for Windows, because the Dev Containers specification does not support Windows container images. Windows runs natively on a Windows host.

## Environment

| Variable | Default | Meaning |
| --- | --- | --- |
| `PHP_VERSION` | `latest 8.3` | the PHP versions to install, separated by spaces; each is `latest`, a major, a major.minor or a full release; on Linux a full release may end in `-zts` |
| `E2E_MAX_JOBS` | `2` | containers that run at once |
| `E2E_RETRY_ATTEMPTS` | `3` | attempts for `vfox search`, with a backoff of 10 seconds per attempt |
| `MAKEFLAGS` | `-j2` | build parallelism inside the Linux containers; a value set on the host is passed through |
| `PHP_WITH_PEAR` | unset | PEAR (`pear` and `pecl`) for PHP 7.4 and later, as in `vfox install`; a value set on the host is passed through, and the runtime check then expects both to run |
| `PHP_WITH_MHASH` | unset | the mhash functions for PHP 8.4 and later, as in `vfox install`; a value set on the host is passed through, and the runtime check then expects `mhash_count` to exist on every version |

## Linux

In the dev container, or on any host with Docker and Go 1.27.1:

```shell
cd tests/e2e
go test -v -timeout 55m -run TestE2E ./linux
PHP_VERSION=latest MAKEFLAGS=-j8 go test -v -timeout 55m -run TestE2E ./linux
```

The second line runs one version of the matrix and gives `make` more jobs, which is faster. The `-zts` container, the run with a space in `VFOX_HOME` and the run with mise still run, so it compiles four PHP builds, not five. The image is built from `tests/e2e/linux/Dockerfile`, and it carries the checkout as the plugin archive that CI makes. Each container compiles its PHP from source, which takes a few minutes.

## Windows

Windows containers need a Windows host with Docker in Windows-container mode, and Go 1.27.1. The suite is x64. The base image is `mcr.microsoft.com/windows/servercore:ltsc2025-KB5122871-amd64`, and its Windows build must match the host's, because process isolation requires it.

```powershell
cd tests\e2e
go test -v -timeout 55m -run TestE2E .\windows
go test -v -timeout 55m -run 'TestE2E/mise' .\windows   # only the runs with mise
```

The image carries mise as well as vfox, pinned by version and sha256 in `tests/e2e/windows/Dockerfile`, which is where to move them. `mise-runner.ps1` is for the CI job and refuses to run elsewhere.

## What the suites check

For each PHP version, in this order:

1. **Plugin:** `vfox add -s` installs the archive, and `vfox info php` links the README.
2. **Unknown version:** `vfox install php@99.0.0` fails and names the version: `PHP version not found: 99.0.0`.
3. **Install:** `vfox install` succeeds. On Linux, its output shows `Verifying checksum` with the 64 digits of a sha256, because PreInstall passes php.net's. On Windows it does too, and the digits must be in the `sha256sum.txt` of windows.php.net; only an archived build has none. On Windows, the image has no Visual C++ runtime: before the install, no folder on the loader's search path holds `vcruntime140.dll`, and after it, `System32` does, because the plugin installed the runtime. The output of the install shows the helper that installs it.
4. **Selection:** `vfox use -p` selects the version. On Linux, `php` resolves to `.vfox/sdks/php/bin/php` in the project, and `PHP_VERSION` matches the version asked for.
5. **Runtime on Linux:** `php -v` starts with the release, `php -m` lists the modules that the build enables (`LinuxModules` in `tests/e2e/common/common.go`, including gmp and sodium, which the image installs), PCRE JIT is enabled (`not compiled in` in the spaced run, which passes `--without-pcre-jit`), `PHP_ZTS` is 1 in the `-zts` container and 0 in the others, gd reports JPEG support, `conf.d/php.ini` is there next to `bin/`, `composer -V` runs; from PHP 7.4 on, `pear` and `pecl` are not installed unless `PHP_WITH_PEAR` is set, and then both run (before 7.4, `pear version` runs); the `mhash_count` function exists unless the PHP version is 8.4 or later and `PHP_WITH_MHASH` is not set; and `vfox list` shows the version.
6. **Runtime on Windows:** the same banner check, with `PHP_ZTS` equal to 1 for the TS build, `openssl` loaded, the `php.ini` the plugin wrote as the one PHP loads, an absolute `extension_dir`, and `composer.bat` working. The suite runs with `VFOX_HOME` set to `C:\vfox home`, a path with a space, so the quoting of install paths is tested.
7. **NTS on Windows:** `vfox install php@<version>-nts` in a project of its own, where `PHP_ZTS` is 0. The runtime is recorded by now, so the output of this install does not show the helper again.
8. **Search:** `vfox search php` lists the version, with retries, since the list is fetched from the network.

On Linux, one more run uses a `VFOX_HOME` with a space, `/root/vfox home`, and builds PHP without PCRE JIT. It runs the same checks as the other runs. It also checks that the install path links to a build directory without spaces, and that `vfox uninstall` removes both the link and the build directory. The run then copies its PHP to `/opt/php-system`, uninstalls vfox's copy, and checks that `vfox link --detect -y php` links the copy, that vfox runs it, and that uninstalling the link leaves the copy in place. The Windows suite does the same with the TS build in `C:\php-system`, for each PHP version.

On Linux, one more container installs PHP 8.3 with mise, with the checkout linked as the plugin (`mise plugins link --force php /plugin`), and then runs `vfox link --detect -y php`. It checks that mise made its link `8`, and that vfox links the folder of the full version instead.

On Windows, one more container installs the Visual C++ runtime of Visual Studio 2022 (14.44) first, with the installer from Microsoft. That is the runtime that earlier versions of the plugin installed on a machine that had none. PHP 8.6 is built with 14.51 and does not start with it. The run checks that the registry records the runtime with the `Installed` and `Minor` values that the plugin reads, that `vfox install php@latest` takes it for too old and installs the latest over it (the output shows the helper), that the registry then records a newer runtime, and that PHP starts and passes the checks of step 6. The other runs start with no runtime, so they never read a recorded one.

On Windows, one more container installs the latest PHP in `C:\José`, `C:\O'Brien`, `C:\a%b` and `C:\a^b`. The code page of its console is 65001, the only one that a container accepts without a terminal. After each install, `php.exe`, started from another folder, loads `openssl` and runs Composer. The system code page of the image does not have the letters of `C:\张伟`, so the install there must fail with the message that names the folder.

On Windows, two more containers install the latest PHP with mise instead of vfox, with the checkout linked as the plugin under the name `php-checkout` (`mise plugins link php-checkout C:\plugin`). It is not linked as `php`, because mise has a `php` plugin built in, which a folder of that name overrides, with a warning: if mise changed that, the runs could test another plugin and still pass. mise runs the plugin on another Lua than vfox does, and three bugs showed under mise only, which the runs of vfox could not see: the Composer installer written with CRLF line breaks, so that its sha384 failed; the installer of the runtime damaged by the UTF-8 decoding that mise's `http.get` applies to a body; and batch files that `cmd.exe` could not start from a path with a space. One container has no Visual C++ runtime, and mise keeps its files in a folder with no space. The other has the runtime of Visual Studio 2022 (14.44) and a folder with a space. Each checks that the install ran the helper, that the registry then records 14.50 or later (the runtime of Visual Studio 2026), and that PHP starts under `mise exec` with `PHP_ZTS` equal to 1, `openssl` loaded, the `php.ini` that the plugin wrote, and `composer` working. The checks that follow the install run the version that it made, by its number, and not `latest`: `mise exec php-checkout@latest` asks the plugin for all its releases on every call, which are requests to windows.php.net, and mise allows them 3 seconds and no retry. When the answer is slow, mise runs the command with no PHP on the PATH, so a check would fail for a slow server, not for the plugin. The same holds for the job below. They share the image of the other runs, so they add no download of the base image and no build.

The Windows (mise) job installs mise on the runner with `jdx/mise-action`, pinned by version and by the sha256 of `mise.exe`, and runs `mise-runner.ps1` twice, with a folder with no space and with a folder with a space. The runner has the Visual C++ runtime, so the job covers the rest of the plugin under mise, and it needs no image: it takes about a minute. Nothing is cached, since the install of PHP is what it tests. `TestMisePinsAgree` checks that the Linux and Windows images and the job use one mise release.

## Local checks

The lint, format and license checks run in the dev container, and the commands are in [development](development.md#local-checks). The license checks also run as containers, on a host without the tools:

```shell
docker run --rm -v "$PWD:/src" ghcr.io/google/addlicense:v1.2.0 -check -f .license.tpl tests/e2e/windows/*.ps1
```

## Known gaps

- The Linux arm64 job and the Windows job run only in CI. The dev container covers Linux amd64, and the Windows suite needs a Windows host.
- The macOS job installs PHP on the runner. The Test Plugin job checks the build's options against the runner's Homebrew, which Linux does not have.
- The suites test one vfox release, the one in the image, not `main`. The runs with mise test one mise release, pinned the same way, on Linux and Windows.
