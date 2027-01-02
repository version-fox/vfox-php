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
	"fmt"
	"os"
	"strings"
	"testing"
	"time"

	"github.com/containerd/platforms"
	"github.com/moby/moby/client"
	specs "github.com/opencontainers/image-spec/specs-go/v1"
	tc "github.com/testcontainers/testcontainers-go"

	"github.com/version-fox/vfox-php/tests/e2e/common"
)

const (
	// imageRepo names the image the containers run.
	imageRepo = "vfox-php-e2e"
	// baseImage must match the Windows Server build of the host: process
	// isolation needs the same release on both sides. PHP publishes Windows
	// builds for x64 and x86 only, so this suite is x64.
	baseImage = "mcr.microsoft.com/windows/servercore:ltsc2025-KB5122871-amd64"
	platform  = "windows/amd64"
	// vfoxHome holds a space on purpose: vfox has to cope with it.
	vfoxHome = `C:\vfox home`
	// comboBudget bounds the whole flow of one container.
	comboBudget = 45 * time.Minute
)

// TestE2E builds the image from tests/e2e/windows/Dockerfile and runs one
// container per PHP version of the matrix. It needs a Windows host with Docker
// in Windows-container mode.
func TestE2E(t *testing.T) {
	if testing.Short() {
		t.Skip("container E2E skipped in -short mode")
	}
	// Ryuk has no Windows image, so the reaper can never start here. Every
	// container is terminated explicitly via t.Cleanup instead.
	t.Setenv("TESTCONTAINERS_RYUK_DISABLED", "true")

	combos, err := common.Matrix()
	if err != nil {
		t.Fatal(err)
	}
	jobs, err := common.MaxJobs()
	if err != nil {
		t.Fatal(err)
	}
	attempts, err := common.RetryAttempts()
	if err != nil {
		t.Fatal(err)
	}
	root, err := common.RepoRoot()
	if err != nil {
		t.Fatal(err)
	}

	ctx := context.Background()
	image := buildImage(ctx, t, root)

	sem := make(chan struct{}, jobs)
	for _, c := range combos {
		t.Run(c.Slug(), func(t *testing.T) {
			t.Parallel()
			sem <- struct{}{}
			defer func() { <-sem }()
			runOne(ctx, t, image, c, attempts)
		})
	}
	t.Run("older_runtime", func(t *testing.T) {
		t.Parallel()
		sem <- struct{}{}
		defer func() { <-sem }()
		runOlderRuntime(ctx, t, image)
	})
	t.Run("folder_names", func(t *testing.T) {
		t.Parallel()
		sem <- struct{}{}
		defer func() { <-sem }()
		runFolderNames(ctx, t, image)
	})
	for _, r := range []miseRun{
		{name: "mise_no_runtime", dir: `C:\mise-plain`},
		{name: "mise_older_runtime", dir: `C:\mise with space`, older: true},
	} {
		t.Run(r.name, func(t *testing.T) {
			t.Parallel()
			sem <- struct{}{}
			defer func() { <-sem }()
			runMise(ctx, t, image, r)
		})
	}
}

// buildImage builds the image the way docker build does: the checkout is the
// context, and the image carries it as the plugin.
func buildImage(ctx context.Context, t *testing.T, root string) string {
	t.Helper()

	provider, err := tc.NewDockerProvider()
	if err != nil {
		t.Fatalf("new docker provider: %v", err)
	}
	t.Cleanup(func() { _ = provider.Close() })

	pf, err := platforms.Parse(platform)
	if err != nil {
		t.Fatalf("invalid platform %s: %v", platform, err)
	}

	tag := "windows-amd64"
	image := imageRepo + ":" + tag
	base := baseImage
	built, err := provider.BuildImage(ctx, &tc.ContainerRequest{
		FromDockerfile: tc.FromDockerfile{
			Context:        root,
			Dockerfile:     "tests/e2e/windows/Dockerfile",
			Repo:           imageRepo,
			Tag:            tag,
			BuildArgs:      map[string]*string{"BASE_IMAGE": &base},
			KeepImage:      true,
			BuildLogWriter: os.Stdout,
			BuildOptionsModifier: func(opts *client.ImageBuildOptions) {
				opts.Platforms = []specs.Platform{pf}
				opts.PullParent = true
			},
		},
	})
	if err != nil {
		t.Fatalf("build image %s: %v", image, err)
	}
	if built != image {
		t.Fatalf("built %s, want %s", built, image)
	}
	return image
}

// startSession starts a container of the image, with VFOX_HOME set to a path with a space, and
// returns the session that drives it, with the cancel function of its time budget. The container
// is terminated when the test ends. label names the run in the errors, and slug names the container.
func startSession(ctx context.Context, t *testing.T, image, label, slug string) (*session, context.CancelFunc) {
	t.Helper()

	// Stock Windows daemons have no "bridge" network, only "nat", and
	// CreateContainer creates the provider's default bridge network when it is
	// missing. Point it at "nat", the daemon default that docker run uses, or
	// every start fails with "could not find plugin bridge".
	provider, err := tc.NewDockerProvider(tc.WithDefaultBridgeNetwork("nat"))
	if err != nil {
		t.Fatalf("[%s] new docker provider: %v", label, err)
	}
	ctr, err := provider.RunContainer(ctx, tc.ContainerRequest{
		Image:         image,
		ImagePlatform: platform,
		Name:          common.ContainerName(slug),
		Env:           map[string]string{"VFOX_HOME": vfoxHome},
	})
	if err != nil {
		t.Fatalf("[%s] start container: %v", label, err)
	}
	t.Cleanup(func() { _ = ctr.Terminate(context.Background()) })

	ctx, cancel := context.WithTimeout(ctx, comboBudget)
	s := &session{t: t, ctx: ctx, ctr: ctr}

	// vfox creates the plugin folder inside VFOX_HOME, but it does not create
	// VFOX_HOME itself: the first `vfox add` fails without these folders.
	s.ok(fmt.Sprintf("New-Item -ItemType Directory -Force -Path '%s', '%s\\plugin' | Out-Null", vfoxHome, vfoxHome))
	return s, cancel
}

// runOlderRuntime installs the latest PHP on a machine that already has the Visual C++
// runtime of Visual Studio 2022, which is what anyone who installed PHP with an earlier
// plugin has: that plugin installed it, and the registry records it. PHP 8.6 is built with
// Visual Studio 2026 and does not start with it, so the plugin has to take the recorded
// runtime for one that is too old, and install the latest over it. The other runs start
// with no runtime at all, so only this one checks the registry values that the plugin reads.
func runOlderRuntime(ctx context.Context, t *testing.T, image string) {
	t.Helper()

	s, cancel := startSession(ctx, t, image, "older runtime", "older-runtime")
	defer cancel()

	t.Logf("=== php@latest on a machine that has the Visual C++ runtime of Visual Studio 2022 ===")

	checkPlugin(s)
	installOlderRuntime(s)
	before := recordedRuntimeMinor(s)
	if before >= vs2026Minor {
		t.Fatalf("the runtime of Visual Studio 2022 is 14.%d, which is not older than 14.%d, where Visual Studio 2026 starts", before, vs2026Minor)
	}
	t.Logf("the registry records the runtime 14.%d before the install", before)

	install := checkInstall(s, "latest")
	checkRedistInstalled(s, install)
	after := recordedRuntimeMinor(s)
	if after <= before {
		t.Fatalf("the registry records 14.%d after the install, which is not newer than the 14.%d it recorded before", after, before)
	}
	t.Logf("the registry records the runtime 14.%d after the install", after)

	version := checkUse(s, "latest")
	checkRuntime(s, version)
	t.Logf("php@latest: all checks passed on the older runtime (%s)", strings.TrimSpace(version))
}

// runFolderNames installs the latest PHP in folders that a Windows user name can lead to, one
// after the other: with a letter that is not ASCII, with an apostrophe, with a percent sign and
// with a caret. The container has no Visual C++ runtime, so the first install runs the installer of
// the runtime from such a folder too. The console of these steps has the code page 65001, UTF-8,
// which is the only one that a container accepts without a terminal. The system code page of the
// image is 1252, which has the letters of José and not those of 张伟. PHP cannot use the last
// folder, and the install has to say so.
func runFolderNames(ctx context.Context, t *testing.T, image string) {
	t.Helper()

	s, cancel := startSession(ctx, t, image, "folder names", "folder-names")
	defer cancel()

	for i, home := range []string{`C:\José`, `C:\O'Brien`, `C:\a%b`, `C:\a^b`} {
		t.Logf("=== php@latest in %s ===", home)
		install := checkFolderInstall(s, home)
		if i == 0 {
			checkRedistInstalled(s, install)
		}
	}
	checkFolderRefused(s, `C:\张伟`)
}

// miseRun is one run with mise: the folder that mise keeps its files in, and whether the machine
// has an older Visual C++ runtime than the latest PHP needs, or none.
type miseRun struct {
	name  string
	dir   string
	older bool
}

// runMise installs the latest PHP with mise, which runs the plugin on another Lua than vfox does,
// on a machine with no Visual C++ runtime, or with the runtime of Visual Studio 2022. Three bugs of
// the plugin showed under mise only, and the E2E runs of vfox could not see them: the Composer
// installer written in text mode, which Windows gives CRLF line breaks and so a failing sha384;
// the installer of the runtime fetched with http.get, whose body mise decodes as UTF-8 text; and
// the batch files, which cmd.exe cannot start from a path with a space when the line begins with a
// quote. The folder of mise holds no space in one run and a space in the other, as the folders of
// a user name with a space do.
func runMise(ctx context.Context, t *testing.T, image string, r miseRun) {
	t.Helper()

	s, cancel := startSession(ctx, t, image, r.name, r.name)
	defer cancel()

	machine := "no runtime"
	if r.older {
		machine = "an older runtime"
	}
	t.Logf("=== php@latest with mise on a machine with %s, in %q ===", machine, r.dir)

	env := miseEnv(r.dir)
	before := 0
	if r.older {
		installOlderRuntime(s)
		before = recordedRuntimeMinor(s)
		if before >= vs2026Minor {
			t.Fatalf("the runtime of Visual Studio 2022 is 14.%d, which is not older than 14.%d, where Visual Studio 2026 starts", before, vs2026Minor)
		}
		t.Logf("the registry records the runtime 14.%d before the install", before)
	} else {
		checkRuntimeOnPath(s, false)
	}

	install := checkMiseInstall(s, env)
	checkRedistInstalled(s, install)
	after := recordedRuntimeMinor(s)
	if after < vs2026Minor {
		t.Fatalf("the registry records the runtime 14.%d after the install, want 14.%d or later, which the latest PHP needs", after, vs2026Minor)
	}
	if r.older && after <= before {
		t.Fatalf("the registry records 14.%d after the install, which is not newer than the 14.%d it recorded before", after, before)
	}
	t.Logf("the registry records the runtime 14.%d after the install", after)
	if !r.older {
		checkRuntimeOnPath(s, true)
	}

	version := checkMisePHP(s, env)
	t.Logf("%s: all checks passed (%s)", r.name, version)
}

// runOne starts the container of one combo and runs its checks in order: the
// plugin, an unknown version, the Visual C++ runtime before the install, the
// install, the runtime after it, the selection, the TS runtime, the NTS build
// and the search. Each step asserts what it finds, and a failure stops the combo.
func runOne(ctx context.Context, t *testing.T, image string, c common.Combo, attempts int) {
	t.Helper()

	s, cancel := startSession(ctx, t, image, "php@"+c.Spec, c.Slug())
	defer cancel()
	ctx = s.ctx

	t.Logf("=== php@%s on %s ===", c.Spec, platform)

	checkPlugin(s)
	checkUnknownVersion(s)
	checkRuntimeOnPath(s, false)
	install := checkInstall(s, c.Spec)
	checkRuntimeOnPath(s, true)
	checkRedistInstalled(s, install)
	version := checkUse(s, c.Spec)
	checkRuntime(s, version)
	checkNTS(s, version)
	checkVersionFile(s, version)
	checkMiseDetectedLink(s, version)
	checkDetectedLink(s, version)
	checkSearch(ctx, s, version, attempts)

	t.Logf("php@%s: all checks passed (%s)", c.Spec, strings.TrimSpace(version))
}
