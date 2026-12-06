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
	checkDetectedLink(s, version)
	checkSearch(ctx, s, version, attempts)

	t.Logf("php@%s: all checks passed (%s)", c.Spec, strings.TrimSpace(version))
}
