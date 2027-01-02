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
	"strings"
	"testing"
)

// registryRecord is what reg query prints for the key of the runtime: the key, then the values
// that the Redistributable writes, one per line, with the line breaks of Windows.
func registryRecord(values ...string) string {
	out := "\r\nHKEY_LOCAL_MACHINE\\SOFTWARE\\Microsoft\\VisualStudio\\14.0\\VC\\Runtimes\\X64\r\n"
	for _, v := range values {
		out += "    " + v + "\r\n"
	}
	return out + "\r\n"
}

// TestRuntimeMinorOf checks the reading of the registry that the older-runtime run depends on,
// against the form that reg query prints. The run itself reads the registry of a real Windows.
func TestRuntimeMinorOf(t *testing.T) {
	full := registryRecord(
		"Installed    REG_DWORD    0x1",
		"Major    REG_DWORD    0xe",
		"Minor    REG_DWORD    0x2c",
		"Bld    REG_DWORD    0x8993",
		"RBld    REG_DWORD    0x0",
		"Version    REG_SZ    v14.44.35211.00",
	)
	for _, tc := range []struct {
		name   string
		output string
		want   int
		fails  bool
	}{
		{"14.44 as the Redistributable of Visual Studio 2022 records it", full, 44, false},
		{"14.52", registryRecord("Installed    REG_DWORD    0x1", "Minor    REG_DWORD    0x34"), 52, false},
		{"14.50", registryRecord("Installed    REG_DWORD    0x1", "Minor    REG_DWORD    0x32"), 50, false},
		{"not installed", registryRecord("Installed    REG_DWORD    0x0", "Minor    REG_DWORD    0x2c"), 0, true},
		{"no Installed value", registryRecord("Minor    REG_DWORD    0x2c"), 0, true},
		{"no Minor value", registryRecord("Installed    REG_DWORD    0x1"), 0, true},
		{"no key", "", 0, true},
	} {
		t.Run(tc.name, func(t *testing.T) {
			got, err := runtimeMinorOf(tc.output)
			if (err != nil) != tc.fails {
				t.Fatalf("runtimeMinorOf: error %v, want an error: %v", err, tc.fails)
			}
			if got != tc.want {
				t.Fatalf("runtimeMinorOf = %d, want %d", got, tc.want)
			}
		})
	}
}

// miseListing is what `mise ls --installed --json <tool>` prints for one installed version, in the
// lines that mise 2026.12.4 prints, with the line breaks of Windows and the path of a run there.
const miseListing = "[\r\n" +
	"  {\r\n" +
	"    \"version\": \"8.6.0\",\r\n" +
	"    \"install_path\": \"C:\\\\mise with space\\\\data\\\\installs\\\\php-checkout\\\\8.6.0\",\r\n" +
	"    \"installed\": true,\r\n" +
	"    \"active\": false\r\n" +
	"  }\r\n" +
	"]\r\n"

// TestMiseVersionOf checks the reading of the version that the install made, against the form that
// mise prints, which the first case is, as captured from a run of mise 2026.12.4 on Linux. The
// notes that mise writes to stderr come in the same output, and the one that the run of CI showed,
// "timed out after 3.00s", holds a bracket of its own.
func TestMiseVersionOf(t *testing.T) {
	captured := "[\n" +
		"  {\n" +
		"    \"version\": \"1.2.3\",\n" +
		"    \"install_path\": \"/tmp/m/data/installs/fake-checkout/1.2.3\",\n" +
		"    \"installed\": true,\n" +
		"    \"active\": false\n" +
		"  }\n" +
		"]\n"
	note := "mise WARN  Failed to resolve tool version list for php-checkout: [--runtime] php-checkout@latest: timed out after 3.00s\r\n"
	for _, tc := range []struct {
		name, output, want string
		fails              bool
	}{
		{"as captured from mise on Linux", captured, "1.2.3", false},
		{"with the line breaks and the path of Windows", miseListing, "8.6.0", false},
		{"a note before the array, with a bracket in it", note + miseListing, "8.6.0", false},
		{"a note after the array", miseListing + note, "8.6.0", false},
		{"no versions installed", "[]\r\n", "", true},
		{"two versions installed", strings.Replace(miseListing, "]\r\n", ",\r\n  {\"version\": \"8.5.0\", \"installed\": true}\r\n]\r\n", 1), "", true},
		{"a version that is not installed", strings.Replace(miseListing, "\"installed\": true", "\"installed\": false", 1), "", true},
		{"an entry with no version", "[{\"installed\": true}]", "", true},
		{"the form without a tool name, an object", "{\r\n  \"php-checkout\": [\r\n    {\"version\": \"8.6.0\", \"installed\": true}\r\n  ]\r\n}\r\n", "", true},
		{"a note and no array", note, "", true},
		{"nothing", "", "", true},
		{"an array that stops short", miseListing[:40], "", true},
	} {
		t.Run(tc.name, func(t *testing.T) {
			got, err := miseVersionOf(tc.output)
			if (err != nil) != tc.fails {
				t.Fatalf("miseVersionOf: error %v, want an error: %v", err, tc.fails)
			}
			if got != tc.want {
				t.Fatalf("miseVersionOf = %q, want %q", got, tc.want)
			}
		})
	}
}

// TestLastLine checks the reading of one value out of the output of a mise step. mise writes its
// own notes to the stream of the program that it runs, so the value is the last line, and a note
// that comes after a blank line or before the value must not be taken for it.
func TestLastLine(t *testing.T) {
	for _, tc := range []struct {
		name, out, want string
	}{
		{"the value alone", "8.6.0", "8.6.0"},
		{"the value and a line break", "8.6.0\r\n", "8.6.0"},
		{"a note before the value", "mise WARN php installed but not activated\r\n8.6.0\r\n", "8.6.0"},
		{"blank lines after the value", "8.6.0\r\n\r\n\r\n", "8.6.0"},
		{"the value of a flag", "mise note\n1", "1"},
		{"nothing", "", ""},
	} {
		t.Run(tc.name, func(t *testing.T) {
			if got := lastLine(tc.out); got != tc.want {
				t.Fatalf("lastLine(%q) = %q, want %q", tc.out, got, tc.want)
			}
		})
	}
}

func TestPublishesSHA256(t *testing.T) {
	sums := strings.Join([]string{
		"aa *php-7.4.33-Win32-vc15-x64.zip",
		"",
		"bb *php-8.4.29-nts-Win32-vs17-x64.zip",
		"cc *php-8.4.29-Win32-vs17-x86.zip",
		"dd *php-debug-pack-8.3.38-Win32-vs16-x64.zip",
		"ee *php-8.5.14-1-Win32-vs17-x64.zip",
		"ff *php-8.5.14-1-nts-Win32-vs17-x64.zip",
		"00 *php-8.2.30-nts-2-Win32-vs16-x64.zip",
	}, "\r\n")
	for spec, want := range map[string]bool{
		"latest":     true,
		"7":          true,
		"7.4":        true,
		"7.4.33":     true,
		"7.4.3":      false,
		"7.4.33-nts": false,
		"8.4.29-nts": true,
		"8.4":        false,
		"8.3":        false,
		"8.5":        true,
		"8.5.14":     true,
		"8.5.14-nts": true,
		"8.5-nts":    true,
		"8.5.1":      false,
		"8.2.30-nts": true,
		"8.2.30":     false,
	} {
		if got := publishesSHA256(sums, spec); got != want {
			t.Errorf("publishesSHA256(%q) = %t, want %t", spec, got, want)
		}
	}
}
