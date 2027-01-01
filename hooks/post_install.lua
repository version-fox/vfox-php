-- Copyright 2026 Han Li and contributors
--
-- Licensed under the Apache License, Version 2.0 (the "License");
-- you may not use this file except in compliance with the License.
-- You may obtain a copy of the License at
--
--   http://www.apache.org/licenses/LICENSE-2.0
--
-- Unless required by applicable law or agreed to in writing, software
-- distributed under the License is distributed on an "AS IS" BASIS,
-- WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
-- See the License for the specific language governing permissions and
-- limitations under the License.

local http = require("http")
local util = require("util")

-- Splits the name of an install into its release and whether it is a thread-safe
-- build: "8.4.5-zts" is the ZTS build of 8.4.5. Any other name is returned as it is.
local function split_zts(name)
    local release = name:match("^(%d+%.%d+%.%d+)%-zts$")
    if release then
        return release, true
    end
    return name, false
end

--- Extension point, called after PreInstall, can perform additional operations,
--- such as file operations for the SDK installation directory or compile source code
--- Currently can be left unimplemented!
function PLUGIN:PostInstall(ctx)
    local sdkInfo = ctx.sdkInfo["php"]
    local path = sdkInfo.path
    if RUNTIME.osType == "windows" then
        InstallComposerForWin(path)
    else
        local source = sdkInfo.note
        if type(source) ~= "string" or source == "" then
            source = sdkInfo.version
        end
        local release, zts = split_zts(source)
        CompileInstallPHP(path, release, zts)
    end
end

-- Returns the body of url, or fails with the reason. A failed or partial
-- download must stop the install, not be written out as an installer.
local function fetch_or_fail(url)
    local resp, err = http.get({ url = url })
    if err ~= nil or resp == nil then
        error("Failed to download " .. url .. ": " .. tostring(err or "no response"))
    end
    if resp.status_code ~= 200 then
        error("Failed to download " .. url .. ": HTTP " .. tostring(resp.status_code))
    end
    return resp.body
end

-- The latest Visual C++ v14 Redistributable, which is where windows.php.net sends the users of
-- PHP 8.6. It runs what every Visual C++ 14 toolset builds, from Visual Studio 2015 to 2026.
-- The aka.ms/vs/17 link that the install used stops at the runtime of Visual Studio 2022, which
-- is 14.44, and PHP 8.6 is built with Visual Studio 2026, which is 14.51.
local function redist_url(arch)
    return "https://aka.ms/vc14/vc_redist." .. arch .. ".exe"
end

-- The first line of an error, without the Lua traceback that mise puts after the reason.
local function reason_of(err)
    return (tostring(err):match("^[^\r\n]*"))
end

-- Downloads url into filename, byte for byte, and returns nil, or the reason that it failed.
-- The runtime's installer is an executable, and http.get cannot carry one: mise decodes its
-- body as UTF-8 text, which rewrites every byte that is not valid UTF-8. http.download_file
-- writes the bytes as they arrive. vfox returns the reason that it failed, and mise raises it.
-- vfox before 0.4.0 has no http.download_file, but its http.get returns the bytes as they are.
local function download_to(url, filename)
    if http.download_file == nil then
        local resp, err = http.get({ url = url })
        if err ~= nil or resp == nil then
            return reason_of(err or "no response")
        end
        if resp.status_code ~= 200 then
            return "HTTP " .. tostring(resp.status_code)
        end
        local _, write_err = util.write_binary_file(filename, resp.body)
        return write_err
    end
    -- A failure is raised (mise) or returned (vfox); nothing comes back when the file was written.
    local ok, err = pcall(http.download_file, { url = url }, filename)
    if not ok or err ~= nil then
        return reason_of(err)
    end
    return nil
end

-- What the registry records of the Redistributable: whether the runtime is installed, and its
-- minor version, which is 44 for 14.44. The minor version is nil when the registry gives none.
-- The runtime is recorded under this key, with Installed set to 0x1, and with its version in
-- the Minor value and in the Version value, as v14.44.35211.00.
-- A 32-bit build reads the x86 record through the 32-bit view of the registry.
local function redist_record(arch)
    local key = "HKLM\\SOFTWARE\\Microsoft\\VisualStudio\\14.0\\VC\\Runtimes\\" .. (arch == "x86" and "X86" or "X64")
    local handle = io.popen('reg query "' .. key .. '" 2>nul', "r")
    if not handle then
        return false, nil
    end
    local output = handle:read("*a") or ""
    handle:close()
    local installed = output:match("Installed%s+REG_DWORD%s+0x(%x+)")
    if installed == nil or tonumber(installed, 16) ~= 1 then
        return false, nil
    end
    local minor = output:match("Minor%s+REG_DWORD%s+0x(%x+)")
    if minor ~= nil then
        return true, tonumber(minor, 16)
    end
    minor = output:match("Version%s+REG_SZ%s+v?%d+%.(%d+)")
    return true, minor and tonumber(minor)
end

-- The minor version of the Visual C++ toolset that built exe: 44 for 14.44, 51 for 14.51. The
-- runtime must be at least as new, and it is the linker version in the PE header that tells:
-- the DOS header holds the offset of the "PE" signature at 0x3C, the COFF header takes 20
-- bytes after it, and the optional header begins with a 2-byte magic and the linker version.
-- Returns nil when exe cannot be read, is not a PE file, or was not linked by toolset 14.
local function toolset_minor(exe)
    local file = io.open(exe, "rb")
    if file == nil then
        return nil
    end
    local head = file:read(4096)
    file:close()
    if head == nil or #head < 0x40 or head:sub(1, 2) ~= "MZ" then
        return nil
    end
    local b1, b2, b3, b4 = head:byte(0x3D, 0x40)
    local offset = b1 + b2 * 256 + b3 * 65536 + b4 * 16777216
    if head:sub(offset + 1, offset + 4) ~= "PE\0\0" then
        return nil
    end
    local major, minor = head:byte(offset + 27, offset + 28)
    if major ~= 14 then
        return nil
    end
    return minor
end

-- Runs a batch file of dir, and returns its exit status. The command starts with @, not with a
-- quote. cmd.exe takes off the first and the last quote of a /c command line that
-- starts with one, and vfox and mise hand the line over differently: vfox runs cmd /d /c line,
-- and mise runs cmd /s /c "line". A line that starts with a quoted path, which holds a space,
-- is read as intended by one of them only. A line that starts with @ is run as it is written by
-- both. call would do the same, but it doubles every ^ of the path.
-- The install path is not written into the batch files. cmd.exe reads a batch file in the code page
-- of the console, which garbles every letter that is not ASCII, and it expands a % in it. The batch
-- files name the files next to them with %~dp0, their own folder, which comes from the command line.
local function run_batch(dir, name)
    return os.execute('@"' .. dir .. "\\" .. name .. '"')
end

-- Stops with a message about the folder when the path holds something that keeps php.exe from
-- starting: php.exe does not find its own DLL in a folder with a ; and cmd.exe replaces %NAME% in
-- the command line. It is called after a failure, so a %NAME% that is no variable does no harm.
local function blame_folder(path)
    if path:find(";", 1, true) or path:find("%%[^%%]+%%") then
        error(
            "PHP does not start from "
                .. path
                .. ", probably because the path holds a ; or the name of a variable between two %. Use a folder without them, which vfox config storage.sdkPath <folder> sets (MISE_DATA_DIR in mise), and install PHP again. Composer was not installed."
        )
    end
end

-- Runs php.exe with arguments, from a batch file with this name, and returns true when it exits 0.
local function run_php(path, name, arguments)
    local bat = path .. "\\" .. name
    local _, err = util.write_file(bat, '"%~dp0php.exe" ' .. arguments)
    if err ~= nil then
        error(err)
    end
    local status = run_batch(path, name)
    os.remove(bat)
    return status == 0
end

-- Returns true when php.exe starts. It needs the runtime, so it runs after the runtime
-- is known to be installed, or after it was installed.
local function php_starts(path)
    return run_php(path, "php_start.bat", '-n -r "exit(0);"')
end

-- Returns true when php.exe loads openssl, which php.ini enables and Composer needs.
local function php_loads_openssl(path)
    return run_php(path, "php_openssl.bat", "-r \"exit(extension_loaded('openssl') ? 0 : 1);\"")
end

-- Installs the runtime silently, run by a batch file. Exit 100: the installer is not
-- signed by Microsoft, so it does not run. Exit 101: Windows does not start it, for
-- instance because the permission prompt was declined. Exit 102: PowerShell itself
-- failed. Any other code is the installer's own. Without administrator rights the
-- installer starts elevated, which shows Windows' permission prompt.
local INSTALL_REDIST_PS1 = [[
param([string] $Installer)
trap { exit 102 }
$signature = Get-AuthenticodeSignature -LiteralPath $Installer
if ($signature.Status -ne 'Valid' -or $signature.SignerCertificate.Subject -notlike '*O=Microsoft Corporation*') { exit 100 }
$admin = (New-Object Security.Principal.WindowsPrincipal ([Security.Principal.WindowsIdentity]::GetCurrent())).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
$start = @{ FilePath = $Installer; ArgumentList = @('/install', '/quiet', '/norestart'); Wait = $true; PassThru = $true }
if (-not $admin) { $start['Verb'] = 'RunAs' }
try {
    $process = Start-Process @start
} catch {
    exit 101
}
exit $process.ExitCode
]]

-- Downloads the runtime that matches the PHP build, and installs it. The download is
-- not pinned, because Microsoft's redirect moves with each update: the installer must
-- carry Microsoft's signature instead. Exit 3010 means the runtime is installed and a
-- restart is pending, so the php.exe check after this one decides. outdated says that
-- the registry records a runtime, which is older than php.exe needs.
local function install_vc_redist(path, arch, outdated)
    local url = redist_url(arch)
    local manual = string.format(
        "Install the %s build from %s yourself, then install PHP again. Composer was not installed.",
        arch,
        url
    )
    local installer = path .. "\\vc_redist." .. arch .. ".exe"
    local failure = download_to(url, installer)
    if failure ~= nil then
        os.remove(installer)
        error(
            string.format(
                "The Visual C++ Redistributable %s, and it could not be downloaded from %s (%s). %s",
                outdated and "is older than this PHP needs" or "is not installed",
                url,
                failure,
                manual
            )
        )
    end

    local script = path .. "\\install_vc_redist.ps1"
    local runBat = path .. "\\install_vc_redist.bat"
    local _, err = util.write_file(script, INSTALL_REDIST_PS1)
    if err ~= nil then
        os.remove(installer)
        error(err)
    end
    -- PowerShell 7 adds its modules to PSModulePath, which this process inherits, and
    -- Windows PowerShell cannot load its Security module from there. The batch file
    -- gives Windows PowerShell its own module path, and runs it by its full path. Then
    -- it writes the helper's exit status to a file, which is how Lua learns the status.
    local statusFile = path .. "\\install_vc_redist.exit"
    local runCommand = '@set "PSModulePath=%SystemRoot%\\System32\\WindowsPowerShell\\v1.0\\Modules"\n"%SystemRoot%\\System32\\WindowsPowerShell\\v1.0\\powershell.exe" -NoProfile -NonInteractive -ExecutionPolicy Bypass -File "%~dp0install_vc_redist.ps1" -Installer "%~dp0vc_redist.'
        .. arch
        .. '.exe"\n@echo %errorlevel% > "%~dp0install_vc_redist.exit"'
    _, err = util.write_file(runBat, runCommand)
    if err ~= nil then
        os.remove(installer)
        os.remove(script)
        error(err)
    end
    -- os.execute reports only 0 for success and 1 for any failure, so the exit status is
    -- read from the status file. A restart-pending exit (3010) reaches Lua as 1 otherwise.
    os.remove(statusFile)
    run_batch(path, "install_vc_redist.bat")
    local status = util.read_file(statusFile)
    os.remove(runBat)
    os.remove(script)
    os.remove(installer)
    os.remove(statusFile)
    local digits = status:match("%-?%d+")
    local code = digits and tonumber(digits)
    if code == nil then
        blame_folder(path)
        error("The Visual C++ Redistributable installer did not report how it ended. " .. manual)
    end
    if code == 100 then
        error(
            "The Visual C++ Redistributable from "
                .. url
                .. " is not signed by Microsoft, so it was not run. "
                .. manual
        )
    elseif code == 101 then
        error(
            "Windows did not start the Visual C++ Redistributable installer, for instance because its permission prompt was declined. "
                .. manual
        )
    elseif code == 102 then
        error("PowerShell could not check or start the Visual C++ Redistributable installer. " .. manual)
    elseif code ~= 0 and code ~= 3010 then
        error("The Visual C++ Redistributable installer exited with code " .. tostring(code) .. ". " .. manual)
    end
end

function InstallComposerForWin(path)
    local arch = RUNTIME.archType == "386" and "x86" or "x64"
    -- php.exe is not run while the runtime is missing: without it, Windows reports the
    -- missing DLL in a message box, and the install must not wait for someone to close it.
    -- A runtime that is older than the toolset that built php.exe is installed over in the same
    -- way, before php.exe is run: PHP 8.6.0, which 14.51 built, did not start with the 14.44 runtime.
    -- When the version of the runtime, or php.exe, cannot be read, the rule is the old one: a
    -- recorded runtime is taken as it is.
    local recorded, minor = redist_record(arch)
    local needed = toolset_minor(path .. "\\php.exe")
    local outdated = recorded and needed ~= nil and minor ~= nil and minor < needed
    if not recorded or outdated then
        install_vc_redist(path, arch, outdated)
    end
    if not php_starts(path) then
        blame_folder(path)
        error(
            string.format(
                "php.exe does not start. The PHP builds need the Microsoft Visual C++ v14 Redistributable (2015-2026): restart Windows and install PHP again. If it still fails, install the latest Redistributable from %s, or repair the Redistributable from Apps & Features. Composer was not installed.",
                redist_url(arch)
            )
        )
    end
    local content, err = util.read_file(path .. "\\php.ini-development")
    if err ~= nil then
        error(err)
    end
    -- Use an absolute extension_dir so php.exe can locate php_openssl.dll
    -- regardless of which CWD it was launched from. The composer-setup
    -- step below invokes php.exe from the user's shell CWD, so a relative
    -- "./ext" path resolves to the wrong directory and fails to load
    -- openssl, breaking the HTTPS download Composer needs.
    -- PHP hands the value to the ANSI API of Windows, so an absolute path in UTF-8 works only when it
    -- is ASCII. Any other path gets "ext", with no "./": Windows then looks next to php.exe. That is
    -- not done for every path, because a PHP that another program loads, such as the Apache module,
    -- would have its extensions looked for next to that program.
    local ascii = not path:find("[^ -~]")
    local ext_dir = ascii and (path .. "\\ext"):gsub("\\", "/") or "ext"
    content = content:gsub(';%s*extension_dir = "ext"', function()
        return 'extension_dir = "' .. ext_dir .. '"'
    end)
    content = content:gsub(";extension=openssl", "extension=openssl")
    content = content:gsub(";extension=php_openssl.dll", "extension=php_openssl.dll")
    _, err = util.write_file(path .. "\\php.ini", content)
    if err ~= nil then
        error(err)
    end
    -- PHP learns its own folder from the ANSI API as well. When the system code page lacks a letter
    -- of the path, PHP does not find the php.ini next to it, and Composer's installer would fail.
    if not ascii and not php_loads_openssl(path) then
        error(
            "PHP cannot load its php.ini and extensions from "
                .. path
                .. ", probably because the path holds a letter that the system code page of Windows does not have. Use a folder with ASCII letters only, which vfox config storage.sdkPath <folder> sets (MISE_DATA_DIR in mise), and install PHP again. Composer was not installed."
        )
    end

    local installer = fetch_or_fail("https://getcomposer.org/installer")
    -- The sha384 that Composer publishes, as lib/php_build.lua checks it on Linux and macOS.
    local expected = (fetch_or_fail("https://composer.github.io/installer.sig"):gsub("%s", ""))
    local setup = path .. "\\composer-setup.php"
    -- The hash is taken of the file, so its bytes are written exactly as downloaded. A text-mode
    -- write turns every LF into CRLF on Windows, in the Lua that mise runs, and the hash check fails.
    _, err = util.write_binary_file(setup, installer)
    if err ~= nil then
        error(err)
    end

    -- Paths that hold spaces must be quoted in the batch files.
    local phpPath = '"%~dp0php.exe"'
    local setupPath = '"%~dp0composer-setup.php"'
    local installPath = '"%~dp0."'

    -- PHP computes the hash, so no crypto library is needed in Lua. It gets the path as an argument:
    -- inside the code, an apostrophe in the path would end the string.
    local verifyBat = path .. "\\composer_verify.bat"
    _, err = util.write_file(
        verifyBat,
        phpPath .. " -r \"exit(hash_file('sha384', $argv[1]) === '" .. expected .. "' ? 0 : 1);\" " .. setupPath
    )
    if err ~= nil then
        error(err)
    end
    local verified = run_batch(path, "composer_verify.bat")
    os.remove(verifyBat)
    if verified ~= 0 then
        os.remove(setup)
        error("The Composer installer does not match the sha384 that Composer publishes; Composer was not installed.")
    end

    local installBat = path .. "\\composer_install.bat"
    _, err = util.write_file(installBat, phpPath .. " " .. setupPath .. " --install-dir=" .. installPath)
    if err ~= nil then
        error(err)
    end
    local code = run_batch(path, "composer_install.bat")
    os.remove(installBat)
    os.remove(setup)
    if code ~= 0 then
        error("Failed to install composer.")
    end

    _, err = util.write_file(path .. "\\composer.bat", '@php "%~dp0composer.phar" %*')
    if err ~= nil then
        error(err)
    end
end

function CompileInstallPHP(path, version, zts)
    if not version:match("^%d+%.%d+%.%d+$") then
        error("Invalid PHP source version: " .. tostring(version))
    end
    -- The build is in lib/php_build.lua. It is loaded here, not at the top, so that the
    -- Windows steps do not need it.
    require("php_build").install(path, version, zts)
end
