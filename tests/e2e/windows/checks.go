// Copyright 2026 Han Li and contributors
//
// Licensed under the Apache License, Version 2.0 (the "License");
// you may not use this file except in compliance with the License.
// You may obtain a copy of the License at
//
//   http://www.apache.org/licenses/LICENSE-2.0
//
// Unless required by applicable law or agreed to in writing, software
// distributed under the License is distributed on an "AS IS" BASIS,
// WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
// See the License for the specific language governing permissions and
// limitations under the License.

package windows

import (
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"regexp"
	"strconv"
	"strings"

	"github.com/version-fox/vfox-php/tests/e2e/common"
)

const (
	// pluginZip is the plugin archive the image builds, made as CI makes it.
	pluginZip = `C:\php-plugin.zip`
	// workDir is the project the TS build is selected in.
	workDir = `C:\work`
	// ntsDir is the project the NTS build is selected in, so the two selections
	// do not share a project file.
	ntsDir = `C:\work-nts`
)

// absoluteDir matches a Windows path that starts at a drive.
var absoluteDir = regexp.MustCompile(`^[A-Za-z]:[/\\]`)

// selectIn is the prefix of a check: it moves into dir and activates vfox
// there, as a prompt does when it starts in that directory.
func selectIn(dir string) string {
	return fmt.Sprintf(`Set-Location '%s'; Invoke-Expression (vfox activate pwsh | Out-String); `, dir)
}

// checkPlugin adds the plugin from its archive, and checks that the notes
// `vfox info` prints link the README.
func checkPlugin(s *session) {
	s.t.Helper()
	s.ok(`vfox add -s '` + pluginZip + `'`)
	info := common.StripANSI(s.ok("vfox info php"))
	if !strings.Contains(info, common.ReadmeURL) {
		s.t.Fatalf("vfox info php does not link the README %s:\n%s", common.ReadmeURL, info)
	}
}

// checkUnknownVersion checks that PreInstall refuses a version no release has,
// and names it in the error vfox prints.
func checkUnknownVersion(s *session) {
	s.t.Helper()
	code, out := s.run(`vfox install 'php@` + common.UnknownVersion + `'`)
	if code == 0 || !strings.Contains(common.StripANSI(out), common.UnknownVersionError) {
		s.t.Fatalf("install php@%s: exit %d, want a failure naming %q:\n%s",
			common.UnknownVersion, code, common.UnknownVersionError, out)
	}
}

// sumsURL is where windows.php.net publishes the sha256 of its current builds. The archive has none.
const sumsURL = "https://windows.php.net/downloads/releases/sha256sum.txt"

// checkInstall installs the spec, checks that vfox verified the download, and returns
// the output of the install.
func checkInstall(s *session, spec string) string {
	s.t.Helper()
	out := s.ok(fmt.Sprintf(`Set-Location '%s'; vfox install 'php@%s'`, workDir, spec))
	checkVerified(s, spec, out)
	return out
}

// checkVerified checks that the install of the spec compared the zip with a sha256 that
// windows.php.net publishes. PreInstall has one for the current builds only, so an archived
// build installs without.
func checkVerified(s *session, spec, out string) {
	s.t.Helper()
	sums := s.ok(fmt.Sprintf(`curl.exe -fsSL --retry 3 --retry-delay 5 --retry-all-errors '%s'`, sumsURL))
	digest := common.VerifiedSHA256(out)
	if digest == "" {
		if publishesSHA256(sums, spec) {
			s.t.Fatalf("php@%s: vfox did not verify the download with a sha256:\n%s", spec, out)
		}
		return
	}
	if !strings.Contains(sums, digest) {
		s.t.Fatalf("php@%s: vfox verified the download with %s, which %s does not list", spec, digest, sumsURL)
	}
}

// publishesSHA256 reports whether sums, the text of sha256sum.txt, lists an x64 build that the
// spec selects. latest is always a current build. A rebuild has its number before or after
// "-nts", as lib/releases.lua reads it: 8.5.12-1-nts and 8.5.12-nts-1.
func publishesSHA256(sums, spec string) bool {
	if spec == "latest" {
		return true
	}
	version, nts := strings.CutSuffix(spec, "-nts")
	pattern := `(?m) \*php-` + regexp.QuoteMeta(version) + `(\.[0-9]+)*`
	if nts {
		pattern += `(-[0-9]+-nts|-nts(-[0-9]+)?)`
	} else {
		pattern += `(-[0-9]+)?`
	}
	return regexp.MustCompile(pattern + `-Win32-[a-z0-9]+-x64\.zip\r?$`).MatchString(sums)
}

// vcRuntimeDLL is the Visual C++ v14 (2015-2026) runtime file that the x64 PHP builds load.
const vcRuntimeDLL = "vcruntime140.dll"

// redistHelper is the PowerShell script that the plugin's install runs, through a
// batch file, to install the runtime. The batch file echoes its command, so the name
// shows in the output of the install that runs it.
const redistHelper = "install_vc_redist.ps1"

const (
	// olderRuntimeURL is the Visual C++ Redistributable of the Visual Studio 2022 channel. Its
	// last build is 14.44, the runtime that earlier versions of the plugin installed.
	olderRuntimeURL = "https://aka.ms/vs/17/release/vc_redist.x64.exe"
	// vs2026Minor is the first minor version of the Visual C++ 14 runtime that comes with
	// Visual Studio 2026, 14.50. PHP 8.6 is built with 14.51.
	vs2026Minor = 50
	// runtimeKey is where the Redistributable records the x64 runtime.
	runtimeKey = `HKLM\SOFTWARE\Microsoft\VisualStudio\14.0\VC\Runtimes\X64`
)

// The values of runtimeKey that the plugin reads, in the form that reg query prints them, as
// the patterns of hooks/post_install.lua read them. A match of either holds the hex digits.
var (
	runtimeInstalled = regexp.MustCompile(`Installed\s+REG_DWORD\s+0x([0-9a-fA-F]+)`)
	runtimeMinor     = regexp.MustCompile(`Minor\s+REG_DWORD\s+0x([0-9a-fA-F]+)`)
)

// installOlderRuntime installs the runtime of Visual Studio 2022 the way a user does, with the
// installer from Microsoft run silently. The image has none, so this is the runtime the registry
// then records.
func installOlderRuntime(s *session) {
	s.t.Helper()
	s.ok(fmt.Sprintf(`$installer = Join-Path $env:TEMP 'vc_redist_vs2022.x64.exe'; `+
		`curl.exe -fsSL --retry 3 --retry-delay 5 --retry-all-errors -o $installer '%s'; `+
		`$process = Start-Process -FilePath $installer -ArgumentList '/install', '/quiet', '/norestart' -Wait -PassThru; `+
		`Remove-Item $installer -ErrorAction SilentlyContinue; `+
		`if ($process.ExitCode -ne 0 -and $process.ExitCode -ne 3010) { throw ('the installer exited ' + $process.ExitCode) }`,
		olderRuntimeURL))
}

// runtimeMinorOf reads the minor version of the runtime, 44 for 14.44, from the output of reg
// query for runtimeKey. It fails when the registry does not record the runtime as installed, or
// gives no Minor value, since the plugin could not read the runtime then.
func runtimeMinorOf(output string) (int, error) {
	if m := runtimeInstalled.FindStringSubmatch(output); m == nil || m[1] != "1" {
		return 0, errors.New("the registry does not record the runtime as installed")
	}
	m := runtimeMinor.FindStringSubmatch(output)
	if m == nil {
		return 0, errors.New("the registry gives no Minor value for the runtime")
	}
	minor, err := strconv.ParseInt(m[1], 16, 32)
	if err != nil {
		return 0, fmt.Errorf("the Minor value 0x%s of the runtime is not a number: %w", m[1], err)
	}
	return int(minor), nil
}

// recordedRuntimeMinor reads the runtime that the registry records, as the plugin does, and
// returns its minor version.
func recordedRuntimeMinor(s *session) int {
	s.t.Helper()
	out := s.ok(fmt.Sprintf(`reg query '%s'`, runtimeKey))
	minor, err := runtimeMinorOf(out)
	if err != nil {
		s.t.Fatalf("%v:\n%s", err, out)
	}
	return minor
}

// checkRedistInstalled checks that the install installed the runtime itself: its
// output shows the helper that the plugin runs for that.
func checkRedistInstalled(s *session, install string) {
	s.t.Helper()
	if !strings.Contains(install, redistHelper) {
		s.t.Fatalf("the install did not run %s, so it did not install the runtime:\n%s", redistHelper, install)
	}
}

// checkRuntimeOnPath checks the Visual C++ runtime that the PHP builds load. The
// image has none, and no folder that the loader searches may hold it before the
// install: the plugin brings it in when php.exe does not start. After the install,
// System32 holds it. The search covers System32, the Windows folder and every PATH
// folder, as the loader does for php.exe.
func checkRuntimeOnPath(s *session, installed bool) {
	s.t.Helper()
	if installed {
		got := strings.TrimSpace(s.ok(fmt.Sprintf(`Test-Path -LiteralPath (Join-Path $env:SystemRoot 'System32\%s')`, vcRuntimeDLL)))
		if got != "True" {
			s.t.Fatalf("System32 has no %s after the install (Test-Path = %q)", vcRuntimeDLL, got)
		}
		return
	}
	found := strings.TrimSpace(s.ok(fmt.Sprintf(`$dirs = @((Join-Path $env:SystemRoot 'System32'), $env:SystemRoot) + ($env:PATH -split ';'); $dirs | Where-Object { $_ } | ForEach-Object { Join-Path $_ '%s' } | Where-Object { Test-Path -LiteralPath $_ }`, vcRuntimeDLL)))
	if found != "" {
		s.t.Fatalf("the runtime is on the search path before the install, so the install would not bring it in:\n%s", found)
	}
}

// checkUse selects the spec in the project, the way the CI workflow does, and
// returns the version that was installed.
func checkUse(s *session, spec string) string {
	s.t.Helper()
	s.ok(fmt.Sprintf(`Set-Location '%s'; vfox use -p 'php@%s'`, workDir, spec))

	project := selectIn(workDir)
	php := strings.TrimSpace(s.ok(project + "(Get-Command php).Source"))
	if !strings.HasSuffix(strings.ToLower(php), `\php.exe`) {
		s.t.Fatalf("php resolves to %q, want a php.exe", php)
	}
	version := strings.TrimSpace(s.ok(project + "php -r 'echo PHP_VERSION;'"))
	pattern, err := common.VersionPattern(spec)
	if err != nil {
		s.t.Fatal(err)
	}
	if !pattern.MatchString(version) {
		s.t.Fatalf("php@%s installed PHP %q", spec, version)
	}
	s.t.Logf("php@%s selected PHP %s", spec, version)
	return version
}

// checkRuntime checks the TS build that was selected: its banner, its thread
// safety, its modules, the php.ini the plugin wrote, composer and what vfox lists.
func checkRuntime(s *session, version string) {
	s.t.Helper()
	project := selectIn(workDir)

	banner := s.ok(project + "php -v")
	if !strings.HasPrefix(banner, "PHP "+version+" (cli)") {
		s.t.Fatalf("php -v does not start with PHP %s (cli):\n%s", version, banner)
	}

	// The plugin lists TS builds under the plain version, so this one is thread-safe.
	// PHP 8.5 defines PHP_ZTS as a bool (true prints 1, false prints nothing);
	// earlier versions define an int. (int) gives 1 or 0 for both.
	if zts := strings.TrimSpace(s.ok(project + "php -r 'echo (int) PHP_ZTS;'")); zts != "1" {
		s.t.Fatalf("PHP_ZTS = %q for the plain version, want 1 (thread-safe)", zts)
	}

	modules := s.ok(project + "php -m")
	if missing := common.MissingModules(modules, common.WindowsModules...); len(missing) > 0 {
		s.t.Fatalf("php -m lacks %v:\n%s", missing, modules)
	}

	// The plugin writes php.ini beside php.exe, with an absolute extension_dir.
	ini := strings.TrimSpace(s.ok(project + "php -r 'echo php_ini_loaded_file();'"))
	if !strings.HasSuffix(strings.ToLower(ini), `\php.ini`) {
		s.t.Fatalf("php loads %q, want the php.ini the plugin wrote", ini)
	}
	if !extensionDirIsAbsolute(s.ok(project + "php -i")) {
		s.t.Fatal("php -i does not show an absolute extension_dir")
	}

	composer := strings.TrimSpace(s.ok(project + "(Get-Command composer).Source"))
	if !strings.HasSuffix(strings.ToLower(composer), `\composer.bat`) {
		s.t.Fatalf("composer resolves to %q, want composer.bat", composer)
	}
	if out := s.ok(project + "composer -V"); !strings.Contains(out, "Composer version") {
		s.t.Fatalf("composer -V printed %q", out)
	}

	listed := s.ok(project + "vfox list php")
	if !common.ListsVersion(listed, version) {
		s.t.Fatalf("vfox list php does not list %s:\n%s", version, listed)
	}
}

// extensionDirIsAbsolute reads the extension_dir line of `php -i`, which shows
// the value set in php.ini and the value in use.
func extensionDirIsAbsolute(info string) bool {
	for _, line := range strings.Split(info, "\n") {
		rest, ok := strings.CutPrefix(strings.TrimSpace(line), "extension_dir => ")
		if !ok {
			continue
		}
		value := strings.SplitN(rest, " => ", 2)[0]
		return absoluteDir.MatchString(value)
	}
	return false
}

// checkNTS installs the NTS build of the version that was selected, in a
// project of its own, and checks that PHP reports itself non-thread-safe.
func checkNTS(s *session, version string) {
	s.t.Helper()
	// The project folder is made here: nothing in the image creates it.
	out := s.ok(fmt.Sprintf(`New-Item -ItemType Directory -Force -Path '%s' | Out-Null; Set-Location '%s'; vfox install 'php@%s-nts'; vfox use -p 'php@%s-nts'`, ntsDir, ntsDir, version, version))
	checkVerified(s, version+"-nts", out)
	// The runtime is recorded by now, so this install must not run its installer again.
	if strings.Contains(out, redistHelper) {
		s.t.Fatalf("the -nts install ran %s again, although the runtime is recorded:\n%s", redistHelper, out)
	}

	project := selectIn(ntsDir)
	if zts := strings.TrimSpace(s.ok(project + "php -r 'echo (int) PHP_ZTS;'")); zts != "0" {
		s.t.Fatalf("PHP_ZTS = %q for the -nts build, want 0", zts)
	}
	if got := strings.TrimSpace(s.ok(project + "php -r 'echo PHP_VERSION;'")); got != version {
		s.t.Fatalf("the -nts build reports PHP %q, want %s", got, version)
	}
}

// checkMiseDetectedLink exercises detection with a real NTS build in a mise
// release folder and a moving junction, without downloading a second PHP.
func checkMiseDetectedLink(s *session, version string) {
	s.t.Helper()
	const data = `C:\mise fixtures\data`
	root := data + `\installs\php`
	release := root + `\` + version
	name := "php@" + version + "-nts"
	s.ok(selectIn(ntsDir) + fmt.Sprintf(`$src = Split-Path (Get-Command php).Source;
		New-Item -ItemType Directory -Path '%[1]s' -Force | Out-Null;
		Get-ChildItem -LiteralPath $src | Copy-Item -Recurse -Destination '%[1]s';
		New-Item -ItemType Junction -Path '%[2]s\%[3]s' -Target '%[1]s' | Out-Null`,
		release, root, strings.Split(version, ".")[0]))
	s.ok(fmt.Sprintf(`vfox uninstall '%s'`, name))

	// mise writes the physical target to its junction. Detect must choose the
	// release even when invoked with a different spelling of the data directory.
	s.ok(`New-Item -ItemType Directory -Path 'C:\mise fixtures\x' | Out-Null;
		New-Item -ItemType Junction -Path 'C:\mise fixtures\view' -Target 'C:\mise fixtures\data' | Out-Null`)
	for _, spelling := range []string{data, `c:\MISE FIXTURES\DATA`, `C:\mise fixtures\\data`, `C:\mise fixtures\.\data`, `C:\mise fixtures\x\..\data`, `C:\mise fixtures\view`} {
		linked := common.StripANSI(s.ok(fmt.Sprintf(`$env:MISE_DATA_DIR = '%s'; vfox link --detect -y php`, spelling)))
		// vfox may clean the prefix when it creates the link. It must still
		// name the exact release, not just the moving major/minor alias.
		want := `\installs\php\` + version
		if !strings.Contains(linked, name) || !strings.Contains(strings.ToLower(linked), want) {
			s.t.Fatalf("mise data %s: PHP was not detected at the release folder:\n%s", spelling, linked)
		}
		listed := common.StripANSI(s.ok("vfox list php"))
		if !strings.Contains(strings.ToLower(listed), want) {
			s.t.Fatalf("mise data %s: the link does not use the release folder:\n%s", spelling, listed)
		}
		s.ok(fmt.Sprintf(`vfox uninstall '%s'`, name))
	}

	// In contrast, an explicit mise link to an external PHP installation must
	// retain its version name, even when the data directory starts with a tilde.
	// Reuse the release above as the external directory without modifying it.
	minor := strings.Join(strings.Split(version, ".")[:2], ".")
	s.ok(fmt.Sprintf(`$aliasRoot = Join-Path $env:USERPROFILE 'mise linked data\installs\php';
		New-Item -ItemType Directory -Path $aliasRoot -Force | Out-Null;
		$alias = Join-Path $aliasRoot '%s';
		New-Item -ItemType Junction -Path $alias -Target '%s' | Out-Null`, minor, release))
	alias := `mise linked data\installs\php\` + minor
	for i, env := range []string{
		`$env:MISE_DATA_DIR = '~\mise linked data'; `,
		fmt.Sprintf(`$env:MISE_DATA_DIR = Join-Path $env:USERPROFILE 'mise linked data';
			$alias = Join-Path $env:USERPROFILE '%s'; $env:PATH = "$alias;$env:PATH"; `, alias),
	} {
		if i > 0 {
			s.ok(fmt.Sprintf(`vfox uninstall '%s'`, name))
		}
		linked := common.StripANSI(s.ok(env + "vfox link --detect -y php"))
		if !strings.Contains(linked, name) || !strings.Contains(linked, alias) {
			s.t.Fatalf("an externally linked mise PHP was not detected at %s:\n%s", alias, linked)
		}
		listed := common.StripANSI(s.ok("vfox list php"))
		if !strings.Contains(listed, alias) {
			s.t.Fatalf("the link does not retain the external mise alias %s:\n%s", alias, listed)
		}
	}
}

// systemPHPWin is a folder of its own at the root of C:, where a PHP installed by
// hand would be. The run keeps a copy of its TS build there, so that
// `vfox link --detect` has an install to find that vfox did not make.
const systemPHPWin = `C:\php-system`

// checkDetectedLink checks that `vfox link --detect` finds a copy of the TS build
// in systemPHPWin and links it under the version name, that vfox runs it, and that
// uninstalling the link leaves the copy where it is. The copy is made from vfox's
// own TS install, which is then uninstalled, so the detection is not of vfox's copy.
func checkDetectedLink(s *session, version string) {
	s.t.Helper()
	s.ok(fmt.Sprintf(`$exe = (Get-ChildItem -Path $env:VFOX_HOME -Recurse -Filter php.exe | Where-Object { $_.Directory.Name -notmatch '-nts' } | Select-Object -First 1).Directory.FullName; Copy-Item -Recurse -Force $exe '%s'`, systemPHPWin))
	if got := strings.TrimSpace(s.ok(fmt.Sprintf(`& '%s\php.exe' -r 'echo PHP_VERSION;'`, systemPHPWin))); got != version {
		s.t.Fatalf("the copy in %s runs PHP %q, want %q", systemPHPWin, got, version)
	}
	s.ok(fmt.Sprintf(`vfox uninstall 'php@%s'`, version))

	linked := common.StripANSI(s.ok("vfox link --detect -y php"))
	if !strings.Contains(linked, systemPHPWin) {
		s.t.Fatalf("vfox link --detect did not link %s:\n%s", systemPHPWin, linked)
	}
	listed := common.StripANSI(s.ok("vfox list php"))
	if !strings.Contains(listed, "linked") || !strings.Contains(listed, systemPHPWin) {
		s.t.Fatalf("vfox list php does not show the link to %s:\n%s", systemPHPWin, listed)
	}

	s.ok(fmt.Sprintf(`Set-Location '%s'; vfox use -p 'php@%s'`, workDir, version))
	project := selectIn(workDir)
	if got := strings.TrimSpace(s.ok(project + "php -r 'echo PHP_VERSION;'")); got != version {
		s.t.Fatalf("the linked PHP runs %q, want %q", got, version)
	}
	s.ok(fmt.Sprintf(`vfox uninstall 'php@%s'`, version))
	if exists := strings.TrimSpace(s.ok(fmt.Sprintf(`Test-Path '%s\php.exe'`, systemPHPWin))); exists != "True" {
		s.t.Fatalf("uninstalling the link removed the copy in %s", systemPHPWin)
	}
}

// checkSearch checks that `vfox search` lists the installed version. The
// listing asks windows.php.net, so it gets the retries.
func checkSearch(ctx context.Context, s *session, version string, attempts int) {
	s.t.Helper()
	err := common.Retry(ctx, attempts, common.RetryBackoff, func() error {
		code, out := s.run(`vfox search 'php'`)
		switch {
		case code != 0:
			return fmt.Errorf("vfox search exited %d:\n%s", code, out)
		case !common.ListsVersion(out, version):
			return fmt.Errorf("vfox search does not list %s:\n%s", version, out)
		}
		return nil
	})
	if err != nil {
		s.t.Fatal(err)
	}
}

// folderEnv starts a step that runs vfox with home as its home.
func folderEnv(home string) string {
	return fmt.Sprintf(`$env:VFOX_HOME = '%s'; `, strings.ReplaceAll(home, `'`, `''`))
}

// addPluginIn makes the folder home, and adds the plugin there.
func addPluginIn(s *session, home string) {
	s.t.Helper()
	s.ok(folderEnv(home) + `New-Item -ItemType Directory -Force -Path $env:VFOX_HOME, (Join-Path $env:VFOX_HOME 'plugin') | Out-Null; ` +
		`vfox add -s '` + pluginZip + `'`)
}

// checkFolderInstall installs the latest PHP in home, and returns the output of the install. It
// runs the php.exe of that home by its path, from another folder: PHP must load openssl, and run
// the Composer next to it.
func checkFolderInstall(s *session, home string) string {
	s.t.Helper()
	addPluginIn(s, home)
	install := s.ok(folderEnv(home) + fmt.Sprintf(`Set-Location '%s'; vfox install 'php@latest'`, workDir))

	php := folderEnv(home) + fmt.Sprintf(`Set-Location '%s'; $php = Get-ChildItem -LiteralPath $env:VFOX_HOME -Recurse -Filter php.exe | Select-Object -First 1; `, workDir)
	modules := s.ok(php + `& $php.FullName -m`)
	if missing := common.MissingModules(modules, common.WindowsModules...); len(missing) > 0 {
		s.t.Fatalf("php -m in %s lacks %v:\n%s", home, missing, modules)
	}
	if out := s.ok(php + `& $php.FullName (Join-Path $php.DirectoryName 'composer.phar') --version`); !strings.Contains(out, "Composer version") {
		s.t.Fatalf("composer --version in %s printed %q", home, out)
	}
	return install
}

// checkFolderRefused checks that an install in home, which PHP cannot use, fails and blames the
// folder.
func checkFolderRefused(s *session, home string) {
	s.t.Helper()
	addPluginIn(s, home)
	code, out := s.run(folderEnv(home) + fmt.Sprintf(`Set-Location '%s'; vfox install 'php@latest'`, workDir))
	if want := "PHP cannot load its php.ini and extensions from"; code == 0 || !strings.Contains(common.StripANSI(out), want) {
		s.t.Fatalf("install in %s: exit %d, want a failure that says %q:\n%s", home, code, want, out)
	}
}

// miseEnv starts a step that runs mise: it puts mise on the PATH, and keeps everything that mise
// stores under dir, so that dir decides whether the folders of mise hold a space, as the folders
// of a user name with a space do. MISE_YES answers the questions that mise would ask.
func miseEnv(dir string) string {
	return fmt.Sprintf(`$env:PATH = 'C:\mise-bin;' + $env:PATH; `+
		`$env:MISE_DATA_DIR = '%[1]s\data'; $env:MISE_CONFIG_DIR = '%[1]s\config'; `+
		`$env:MISE_CACHE_DIR = '%[1]s\cache'; $env:MISE_STATE_DIR = '%[1]s\state'; `+
		`$env:MISE_YES = '1'; `, dir)
}

// lastLine returns the last line of out that is not empty. mise writes its own notes to the
// same stream as the program that it runs, so a step that wants one value reads the last line.
func lastLine(out string) string {
	lines := strings.Split(strings.TrimSpace(out), "\n")
	return strings.TrimSpace(lines[len(lines)-1])
}

// misePlugin is the name under which the checkout is linked into mise. It is not "php": mise has
// a plugin of that name built in, a folder of that name overrides it with a warning, and a
// change in how mise treats the override would let the runs test another plugin and still pass.
// No plugin that comes with mise can have this name, so the runs can only test the checkout.
const misePlugin = "php-checkout"

// checkMiseInstall links the plugin of this checkout into mise, and installs the latest PHP
// with it, which is what `mise install php@latest` does for a user of the plugin. It returns
// the output of the install.
func checkMiseInstall(s *session, env string) string {
	s.t.Helper()
	s.ok(env + `mise plugins link ` + misePlugin + ` 'C:\plugin'`)
	return s.ok(env + `mise install ` + misePlugin + `@latest`)
}

// miseInstalled is what `mise ls --json` says of one installed version of a tool.
type miseInstalled struct {
	Version   string `json:"version"`
	Installed bool   `json:"installed"`
}

// jsonArrayLine matches the start of a line that begins with a bracket, where the array of
// `mise ls --json` begins. The notes that mise writes to stderr never begin a line with one.
var jsonArrayLine = regexp.MustCompile(`(?m)^\[`)

// miseVersionOf reads the version that the install made from the output of
// `mise ls --installed --json <tool>`: a JSON array with an entry for each installed version, which
// must be exactly one. The output of a step holds the notes that mise writes to stderr as well, so
// the array is the part from the first line that begins with a bracket.
func miseVersionOf(output string) (string, error) {
	loc := jsonArrayLine.FindStringIndex(output)
	if loc == nil {
		return "", errors.New("the output of mise holds no list of installed versions")
	}
	var listed []miseInstalled
	if err := json.NewDecoder(strings.NewReader(output[loc[0]:])).Decode(&listed); err != nil {
		return "", fmt.Errorf("the list of installed versions is not JSON: %w", err)
	}
	if len(listed) != 1 {
		return "", fmt.Errorf("mise lists %d installed versions, want the one that the install made", len(listed))
	}
	if !listed[0].Installed || listed[0].Version == "" {
		return "", fmt.Errorf("mise lists %+v, which is not an installed version", listed[0])
	}
	return listed[0].Version, nil
}

// checkMiseVersion asks mise which version the install made, and checks that it is a release.
// mise lists what is installed from the folders that it keeps, so this makes no request.
func checkMiseVersion(s *session, env string) string {
	s.t.Helper()
	out := s.ok(env + `mise ls --installed --json ` + misePlugin)
	version, err := miseVersionOf(out)
	if err != nil {
		s.t.Fatalf("%v:\n%s", err, out)
	}
	pattern, err := common.VersionPattern("latest")
	if err != nil {
		s.t.Fatal(err)
	}
	if !pattern.MatchString(version) {
		s.t.Fatalf("mise installed PHP %q, which is not a release", version)
	}
	return version
}

// checkMisePHP checks the PHP that mise installed, as checkUse and checkRuntime check the one
// that vfox installed: its version, its banner, its thread safety, the modules and the php.ini
// that the plugin gives it, and composer. It returns the version.
//
// The checks run the version that the install made, by its number, and not "latest".
// `mise exec php-checkout@latest` asks the plugin for all its releases on every call, which are
// requests to windows.php.net, and mise allows them 3 seconds and no retry. When the answer is slow,
// mise prints "timed out after 3.00s" and runs the command with no PHP on the PATH, so a check
// would fail for a slow server, not for the plugin. An installed version needs no request.
func checkMisePHP(s *session, env string) string {
	s.t.Helper()
	version := checkMiseVersion(s, env)
	run := func(command string) string {
		return s.ok(env + `mise exec ` + misePlugin + `@` + version + ` -- ` + command)
	}

	if got := lastLine(run(`php -r 'echo PHP_VERSION;'`)); got != version {
		s.t.Fatalf("mise installed PHP %s, and php says %q", version, got)
	}
	s.t.Logf("mise installed PHP %s", version)

	if banner := run(`php -v`); !strings.Contains(banner, "PHP "+version+" (cli)") {
		s.t.Fatalf("php -v does not say PHP %s (cli):\n%s", version, banner)
	}
	// The plugin lists TS builds under the plain version, so this one is thread-safe.
	if zts := lastLine(run(`php -r 'echo (int) PHP_ZTS;'`)); zts != "1" {
		s.t.Fatalf("PHP_ZTS = %q for the plain version, want 1 (thread-safe)", zts)
	}
	if modules := run(`php -m`); len(common.MissingModules(modules, common.WindowsModules...)) > 0 {
		s.t.Fatalf("php -m lacks %v:\n%s", common.MissingModules(modules, common.WindowsModules...), modules)
	}
	if ini := lastLine(run(`php -r 'echo php_ini_loaded_file();'`)); !strings.HasSuffix(strings.ToLower(ini), `\php.ini`) {
		s.t.Fatalf("php loads %q, want the php.ini the plugin wrote", ini)
	}
	if out := run(`composer --version`); !strings.Contains(out, "Composer version") {
		s.t.Fatalf("composer --version printed %q", out)
	}
	return version
}
