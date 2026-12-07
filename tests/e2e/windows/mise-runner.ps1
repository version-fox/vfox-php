<#
 Copyright 2026 Han Li and contributors

 Licensed under the Apache License, Version 2.0 (the "License");
 you may not use this file except in compliance with the License.
 You may obtain a copy of the License at

     http://www.apache.org/licenses/LICENSE-2.0

 Unless required by applicable law or agreed to in writing, software
 distributed under the License is distributed on an "AS IS" BASIS,
 WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
 See the License for the specific language governing permissions and
 limitations under the License.
#>

# CI only (the Windows (mise) job of the E2E workflow): installs the latest PHP with mise on the
# runner, with this checkout as the plugin, and checks it, as the container suite does for the
# machines that have no Visual C++ runtime or an older one. The runner has the runtime, so what this
# run covers is the rest of the plugin under mise: the Composer installer, which mise's Lua on
# Windows used to write with CRLF line breaks, and the batch files, which cmd.exe could not start
# from a folder with a space. It takes about a minute.
#
# -Dir is the folder that mise keeps everything in: its data, config, cache and state. The job
# runs this script twice, with a folder with no space and with a folder with a space, as the
# folders of a user name with a space are.
param(
    [Parameter(Mandatory)] [string] $Dir
)

$ErrorActionPreference = 'Stop'
# A native command that exits non-zero stops the script, with its own output above the error.
$PSNativeCommandUseErrorActionPreference = $true

if (-not $env:GITHUB_ACTIONS) { throw 'FAIL this script is for CI runners only' }

$plugin = (Resolve-Path (Join-Path $PSScriptRoot '..\..\..')).Path
# The checkout is linked as php-checkout, not as php: mise has a plugin of that name built in, which
# a folder of that name overrides with a warning. No plugin that comes with mise has this name, so
# the run can only test the checkout, whatever mise does about overrides one day.
$tool = 'php-checkout'
$env:MISE_DATA_DIR = Join-Path $Dir 'data'
$env:MISE_CONFIG_DIR = Join-Path $Dir 'config'
$env:MISE_CACHE_DIR = Join-Path $Dir 'cache'
$env:MISE_STATE_DIR = Join-Path $Dir 'state'
$env:MISE_YES = '1'

# Stops the script with the message, and the output that the check was made on.
function Assert-That {
    param(
        [Parameter(Mandatory)] [bool] $Condition,
        [Parameter(Mandatory)] [string] $Message,
        [string] $Output = ''
    )
    if (-not $Condition) {
        if ($Output) { Write-Output $Output }
        throw "FAIL $Message"
    }
    Write-Output "PASS $Message"
}

# Runs a program of the PHP that mise installed, as the version that the install made, which is
# $spec once the install has run. mise writes its own notes to stderr, so the value that a step
# wants is what the program printed to stdout.
function Invoke-Php {
    param([Parameter(Mandatory)] [string[]] $Command)
    return @(& mise exec $spec -- @Command)
}

Write-Output "mise $((& mise --version) -join ' '), everything under '$Dir' (a space in it: $($Dir.Contains(' ')))"

& mise plugins link $tool $plugin
& mise install "$tool@latest"

# Everything after the install runs the version that it made, by its number, and not "latest".
# `mise exec php-checkout@latest` asks the plugin for all its releases on every call, which are
# requests to windows.php.net, and mise allows them 3 seconds and no retry. When the answer is slow,
# mise prints "timed out after 3.00s" and runs the command with no PHP on the PATH, so a check would
# fail for a slow server, not for the plugin. mise lists what is installed from its own folders,
# which needs no request, and an installed version needs none either.
$installed = @(& mise ls --installed --json $tool | ConvertFrom-Json)
Assert-That ($installed.Count -eq 1) "mise lists one installed version of $tool" "$($installed.Count) versions: $(($installed | ForEach-Object { $_.version }) -join ', ')"
$version = $installed[0].version
Assert-That ($version -match '^\d+\.\d+\.\d+$') "mise installed a PHP release: $version" "$version"
$spec = "$tool@$version"

$reported = (Invoke-Php 'php', '-r', 'echo PHP_VERSION;') | Select-Object -Last 1
Assert-That ($reported -eq $version) 'php says the version that mise installed' "$reported, want $version"

$where = (& mise where $spec | Select-Object -Last 1)
Assert-That ($where.StartsWith($env:MISE_DATA_DIR)) 'PHP is in the folder that was given to mise' "$where, want it under $env:MISE_DATA_DIR"

$banner = (Invoke-Php 'php', '-v') -join "`n"
Assert-That ($banner.Contains("PHP $version (cli)")) 'php -v starts, and says the release' $banner

$zts = (Invoke-Php 'php', '-r', 'echo (int) PHP_ZTS;') | Select-Object -Last 1
Assert-That ($zts -eq '1') 'the plain version is the thread-safe build' $zts

$modules = Invoke-Php 'php', '-m'
Assert-That (($modules | ForEach-Object { $_.Trim() }) -contains 'openssl') 'openssl is loaded, which the php.ini of the plugin enables' ($modules -join "`n")

$ini = (Invoke-Php 'php', '-r', 'echo php_ini_loaded_file();') | Select-Object -Last 1
Assert-That ($ini.ToLowerInvariant().EndsWith('\php.ini')) 'php loads the php.ini that the plugin wrote' $ini

# The plugin installed Composer, which checks its installer against the sha384 that Composer
# publishes: the check that failed when the installer was written in text mode.
$composer = (Invoke-Php 'composer', '--version') -join "`n"
Assert-That ($composer -match 'Composer version') 'composer runs' $composer

Write-Output "PASS PHP $version installed with mise under '$Dir'"
