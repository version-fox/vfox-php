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

package.path = "./lib/?.lua;" .. package.path
PLUGIN = {}
RUNTIME = { osType = "windows" }
local util = require("util")
-- The writers of util, before the fakes below replace them: the text-mode test at the end of
-- the file runs them on an io.open that translates line breaks as Windows does.
local real_write_file, real_write_binary_file = util.write_file, util.write_binary_file

-- The fakes and the test share one table, and only its fields change: the
-- Lua runtime used here does not see a local that a function has rebound.
-- registered says whether the registry records the runtime, and runtime_minor which one: 52 is
-- 14.52. php_exe holds the bytes of php.exe that the plugin reads, or nil when there is no file.
-- The batch files report the exit statuses the test sets: php.exe starts with start_exit, or
-- with start_after_redist once the runtime's installer has run.
local S = {}

-- Every test starts from a clean state.
local function reset(overrides)
    for key in pairs(S) do
        S[key] = nil
    end
    S.files = {}
    S.binary = {}
    S.commands = {}
    S.queries = {}
    S.removed = {}
    S.urls = {}
    S.gets = {}
    S.downloads = {}
    S.registered = true
    S.runtime_minor = 52
    S.php_exe = nil
    -- download_raises: a failed http.download_file raises, as mise's does. Otherwise it returns
    -- the reason, as vfox's does.
    S.download_raises = false
    S.verify_exit = 0
    S.start_exit = 0
    S.start_after_redist = 0
    -- What the check answers that php.exe loads openssl with the php.ini next to it.
    S.openssl_exit = 0
    S.redist_exit = 0
    S.redist_ran = false
    S.redist_resp = { status_code = 200, body = "MZ\r\n\0" }
    -- The batch file writes the exit status; false means it wrote nothing.
    S.redist_status_file = true
    S.sig = { status_code = 200, body = "  ABCDEF\n" }
    -- What getcomposer.org serves as the installer, and, when set, what the hash check answers.
    S.installer_body = "composer installer"
    S.verify = nil
    for key, value in pairs(overrides or {}) do
        S[key] = value
    end
end
reset()

-- The status file of the runtime's installer is read back. Like the real util.read_file,
-- a file that is not there gives "" and an error.
util.read_file = function(filename)
    if filename:find("install_vc_redist.exit", 1, true) then
        if S.redist_status == nil then
            return "", "Failed to open file: " .. filename
        end
        return S.redist_status
    end
    return ';extension_dir = "ext"\n;extension=openssl\n;extension=php_openssl.dll\n'
end
util.write_file = function(path, content)
    -- fail_write names a file that cannot be written, as a read-only folder would.
    if S.fail_write and path:find(S.fail_write, 1, true) then
        return false, "Failed to open file for writing: " .. path
    end
    S.files[path] = content
    return true
end
-- The runtime's installer is written as bytes, never through the text writer.
util.write_binary_file = function(path, content)
    S.binary[path] = content
    return true
end
-- What reg query prints for the key of the runtime, when the Redistributable has recorded it:
-- the values it writes, one per line. registry_text replaces the whole output.
local function registry_output()
    if S.registry_text ~= nil then
        return S.registry_text
    end
    if not S.registered then
        return ""
    end
    local lines = {
        "",
        "HKEY_LOCAL_MACHINE\\SOFTWARE\\Microsoft\\VisualStudio\\14.0\\VC\\Runtimes\\X64",
        "    Installed    REG_DWORD    0x1",
    }
    if S.runtime_minor then
        table.insert(lines, "    Major    REG_DWORD    0xe")
        table.insert(lines, string.format("    Minor    REG_DWORD    0x%x", S.runtime_minor))
        table.insert(lines, "    Bld    REG_DWORD    0x8993")
        table.insert(lines, string.format("    Version    REG_SZ    v14.%d.35211.00", S.runtime_minor))
    end
    return table.concat(lines, "\r\n") .. "\r\n\r\n"
end
io.popen = function(command)
    S.queries[#S.queries + 1] = command
    local output = registry_output()
    return {
        read = function()
            return output
        end,
        close = function() end,
    }
end
-- The plugin reads php.exe to learn which Visual C++ toolset built it. No other file is opened
-- for reading here, and a file that is not there gives nil, as the real io.open does.
io.open = function(filename, mode)
    if filename:find("php.exe", 1, true) and S.php_exe ~= nil then
        return {
            read = function(_, count)
                return S.php_exe:sub(1, count)
            end,
            close = function() end,
        }
    end
    return nil
end
package.preload.http = function()
    return {
        get = function(args)
            S.urls[#S.urls + 1] = args.url
            S.gets[#S.gets + 1] = args.url
            if args.url == "https://composer.github.io/installer.sig" then
                return S.sig
            end
            if args.url:find("^https://aka%.ms/") then
                -- redist_get_error: the request itself fails, as when the connection is refused.
                if S.redist_get_error then
                    return nil, S.redist_get_error
                end
                return S.redist_resp
            end
            return { status_code = 200, body = S.installer_body }
        end,
        -- Writes the response to the file as bytes. vfox returns the reason a download failed,
        -- and mise raises it.
        download_file = function(args, filename)
            S.urls[#S.urls + 1] = args.url
            S.downloads[#S.downloads + 1] = { url = args.url, filename = filename }
            if S.redist_resp.status_code ~= 200 then
                local reason = "unexpected status " .. tostring(S.redist_resp.status_code)
                if S.download_raises then
                    -- mise raises the reason, with the Lua traceback of its async runtime after it.
                    error(reason .. "\nstack traceback:\n\t[C]: in local 'poll'\n\t__mlua_async_poll:29", 0)
                end
                return reason
            end
            S.binary[filename] = S.redist_resp.body
        end,
    }
end
os.execute = function(command)
    S.commands[#S.commands + 1] = command
    if command:find("php_start.bat", 1, true) then
        if S.redist_ran then
            return S.start_after_redist
        end
        return S.start_exit
    end
    if command:find("php_openssl.bat", 1, true) then
        return S.openssl_exit
    end
    if command:find("install_vc_redist.bat", 1, true) then
        S.redist_ran = true
        -- The batch file writes the helper's exit status to the status file. Like vfox's
        -- os.execute, the return value is only 0 or 1, so 3010 comes back as 1.
        S.redist_status = S.redist_status_file and tostring(S.redist_exit) or nil
        return S.redist_exit == 0 and 0 or 1
    end
    if command:find("composer_verify.bat", 1, true) then
        if S.verify then
            return S.verify()
        end
        return S.verify_exit
    end
    return 0
end
os.remove = function(path)
    S.removed[#S.removed + 1] = path
end
dofile("hooks/post_install.lua")

local function post_install(path)
    PLUGIN:PostInstall({ sdkInfo = { php = { path = path, version = "8.4.2" } } })
end

local function fails(fn, expected)
    local ok, err = pcall(fn)
    assert(not ok and tostring(err):find(expected, 1, true), tostring(err))
end

-- Returns the message of the failure that fn raises.
local function error_of(fn)
    local ok, err = pcall(fn)
    assert(not ok, "the install must fail")
    return tostring(err)
end

local function contains(list, value)
    for _, item in ipairs(list) do
        if item == value then
            return true
        end
    end
    return false
end

local path = "C:\\SDKs\\100% PHP"
local installer = path .. "\\vc_redist.x64.exe"
-- The latest v14 Redistributable, which is the one that windows.php.net sends users to.
local redist_url = "https://aka.ms/vc14/vc_redist.x64.exe"

-- A successful install with the runtime recorded: the registry says so, php.exe starts,
-- then the php.ini, both downloads, the check, and the install.
post_install(path)
assert(#S.queries == 1 and S.queries[1]:find("VisualStudio\\14.0\\VC\\Runtimes\\X64", 1, true), S.queries[1])
local ini = assert(S.files[path .. "\\php.ini"])
assert(ini:find('extension_dir = "C:/SDKs/100% PHP/ext"', 1, true), ini)
assert(ini:find("\nextension=openssl\n", 1, true), ini)
assert(ini:find("\nextension=php_openssl.dll\n", 1, true), ini)
assert(#S.urls == 2, "the runtime is not downloaded when it is recorded")
assert(S.urls[1] == "https://getcomposer.org/installer", S.urls[1])
assert(S.urls[2] == "https://composer.github.io/installer.sig", S.urls[2])
-- PHP hashes the installer on disk, so it is written as the bytes that were downloaded, and
-- never through the text writer, which turns every LF into CRLF on Windows.
assert(S.binary[path .. "\\composer-setup.php"] == "composer installer", "the installer must be written as its bytes")
assert(S.files[path .. "\\composer-setup.php"] == nil, "the Composer installer must not go through the text writer")
-- The signature is trimmed, and PHP compares it with the installer's sha384.
local verify = assert(S.files[path .. "\\composer_verify.bat"])
assert(verify:find("=== 'ABCDEF'", 1, true), verify)
assert(verify:find("hash_file('sha384', $argv[1])", 1, true), verify)
assert(verify:sub(-#' "%~dp0composer-setup.php"') == ' "%~dp0composer-setup.php"', verify)
-- Every batch file is started by its quoted path, so a path with spaces stays one argument for
-- cmd.exe. The command starts with @, not with a quote: cmd.exe takes off the first and the
-- last quote of a command line that starts with one, and vfox and mise hand the line over
-- differently, so a line that starts with a quoted path breaks in one of them.
assert(#S.commands == 3, #S.commands)
assert(S.commands[1] == '@"' .. path .. '\\php_start.bat"', S.commands[1])
assert(S.commands[2] == '@"' .. path .. '\\composer_verify.bat"', S.commands[2])
assert(S.commands[3] == '@"' .. path .. '\\composer_install.bat"', S.commands[3])
for _, command in ipairs(S.commands) do
    assert(
        command:sub(1, 1) ~= '"',
        "a command that starts with a quote is read differently by vfox and mise: " .. command
    )
end
local start = assert(S.files[path .. "\\php_start.bat"])
assert(start == '"%~dp0php.exe" -n -r "exit(0);"', start)
local install = assert(S.files[path .. "\\composer_install.bat"])
assert(install == '"%~dp0php.exe" "%~dp0composer-setup.php" --install-dir="%~dp0."', install)
print("Windows PHP extension path substitution and composer install passed")

-- No batch file holds the install path, whatever the path is: cmd.exe reads a batch file in the code
-- page of the console and expands a % in it, and an apostrophe ends a string of the PHP code in it.
-- The runtime is not recorded here, so that every batch file is written.
for _, folder in ipairs({ "José", "张伟", "O'Brien", "a%b", "a^b" }) do
    local dir = "C:\\Users\\" .. folder .. "\\php"
    reset({ registered = false })
    post_install(dir)
    local batch_files = 0
    for name, text in pairs(S.files) do
        if name:find("%.bat$") then
            batch_files = batch_files + 1
            assert(not text:find(folder, 1, true), name .. " holds the install path: " .. text)
        end
    end
    -- PHP loads a DLL by an absolute path only when the path is ASCII. Any other path gets "ext", and
    -- there the install checks that PHP finds its php.ini and openssl.
    local is_ascii = folder ~= "José" and folder ~= "张伟"
    local value = is_ascii and "C:/Users/" .. folder .. "/php/ext" or "ext"
    local text = S.files[dir .. "\\php.ini"]
    assert(text:find('extension_dir = "' .. value .. '"\n', 1, true), text)
    assert(contains(S.commands, '@"' .. dir .. '\\php_openssl.bat"') == not is_ascii, "the check of openssl")
    assert(batch_files == (is_ascii and 5 or 6), batch_files)
end
print("Windows keeps the install path out of the batch files")

-- PHP does not find its php.ini in a folder with a letter that the system code page does not have.
-- The install blames the folder, not the runtime or the download, and does not fetch Composer.
reset({ openssl_exit = 1 })
local folder_message = error_of(function()
    post_install("C:\\Users\\张伟\\php")
end)
assert(
    folder_message:find("PHP cannot load its php.ini and extensions from C:\\Users\\张伟\\php,", 1, true),
    folder_message
)
assert(folder_message:find("vfox config storage.sdkPath", 1, true), folder_message)
assert(not folder_message:find("Redistributable", 1, true), folder_message)
assert(#S.urls == 0, "Composer is not downloaded for a folder that PHP cannot use")
print("Windows names the folder when PHP cannot load its php.ini from it")

-- php.exe does not start from a folder with a ; in its path, and cmd.exe replaces %NAME%. The install
-- blames the folder, whether php.exe did not start or the batch file of the runtime did not run.
for _, folder in ipairs({ "a;b", "a%TEMP%b" }) do
    for _, state in ipairs({ { start_exit = 1 }, { registered = false, redist_status_file = false } }) do
        reset(state)
        folder_message = error_of(function()
            post_install("C:\\Users\\" .. folder .. "\\php")
        end)
        assert(
            folder_message:find("PHP does not start from C:\\Users\\" .. folder .. "\\php,", 1, true),
            folder_message
        )
        assert(folder_message:find("vfox config storage.sdkPath", 1, true), folder_message)
        assert(not folder_message:find("Redistributable", 1, true), folder_message)
        assert(S.files["C:\\Users\\" .. folder .. "\\php\\php.ini"] == nil, "nothing may be written")
    end
end
print("Windows names the folder when php.exe does not start from it")

-- An installer that does not match the published sha384 is never installed.
reset({ verify_exit = 1 })
fails(function()
    post_install(path)
end, "does not match the sha384")
assert(#S.commands == 2, "the installer must not run after a failed check")
assert(S.removed[#S.removed] == path .. "\\composer-setup.php", S.removed[#S.removed])
print("Windows composer installer verification refuses a mismatch")

-- Without the published signature there is nothing to check against: stop.
reset({ sig = { status_code = 503, body = "" } })
fails(function()
    post_install(path)
end, "HTTP 503")
assert(
    #S.commands == 1 and S.commands[1]:find("php_start.bat", 1, true),
    "only the start check may run before the signature"
)
print("Windows composer installer stops when the signature cannot be fetched")

-- The runtime is not recorded: it is downloaded from Microsoft, written as bytes, and
-- installed by the helper. Then php.exe starts, and the install carries on.
reset({ registered = false })
post_install(path)
assert(S.urls[1] == redist_url, S.urls[1])
assert(S.binary[installer] == "MZ\r\n\0", "the installer must be written as its bytes")
assert(S.files[installer] == nil, "the installer must not go through the text writer")
local helper = assert(S.files[path .. "\\install_vc_redist.ps1"])
assert(helper:find("Get-AuthenticodeSignature", 1, true), helper)
assert(helper:find("O=Microsoft Corporation", 1, true), helper)
assert(helper:find("trap { exit 102 }", 1, true), helper)
local run = assert(S.files[path .. "\\install_vc_redist.bat"])
assert(run:find('-File "%~dp0install_vc_redist.ps1" -Installer "%~dp0vc_redist.x64.exe"', 1, true), run)
-- The batch file then writes the helper's exit status, which Lua reads back.
assert(run:find('@echo %errorlevel% > "%~dp0install_vc_redist.exit"', 1, true), run)
-- PowerShell 7 puts its modules on PSModulePath, so the batch file gives Windows PowerShell
-- its own module path, and runs it by its full path.
assert(run:find('@set "PSModulePath=%SystemRoot%\\System32\\WindowsPowerShell\\v1.0\\Modules"', 1, true), run)
assert(run:find('"%SystemRoot%\\System32\\WindowsPowerShell\\v1.0\\powershell.exe" -NoProfile', 1, true), run)
-- php.exe is not run before the installer: the installer runs, php.exe is checked, then
-- the composer steps.
assert(#S.commands == 4, #S.commands)
assert(S.commands[1]:find("install_vc_redist.bat", 1, true), S.commands[1])
assert(S.commands[2]:find("php_start.bat", 1, true), S.commands[2])
assert(S.files[path .. "\\php.ini"] ~= nil, "php.ini is written once php.exe starts")
for _, file in ipairs({
    installer,
    path .. "\\install_vc_redist.ps1",
    path .. "\\install_vc_redist.bat",
    path .. "\\install_vc_redist.exit",
}) do
    assert(contains(S.removed, file), "the runtime's files are removed: " .. file)
end
print("Windows installs the runtime when it is not recorded, then carries on")

-- The runtime is recorded, but php.exe does not start: nothing is downloaded, and the
-- install says what to repair.
reset({ start_exit = 1 })
local message = error_of(function()
    post_install(path)
end)
assert(message:find("php.exe does not start", 1, true), message)
assert(message:find("repair the Redistributable from Apps & Features", 1, true), message)
assert(#S.urls == 0, "nothing may be downloaded when the runtime is recorded")
assert(#S.commands == 1, "only the start check may run")
assert(S.files[path .. "\\php.ini"] == nil, "nothing may be written when php.exe does not start")
print("Windows reports a recorded runtime that php.exe cannot use, with the repair to make")

-- A runtime that cannot be downloaded stops the install before anything else is written.
reset({ registered = false, redist_resp = { status_code = 503, body = "" } })
message = error_of(function()
    post_install(path)
end)
assert(message:find("is not installed, and it could not be downloaded from " .. redist_url, 1, true), message)
assert(message:find("Install the x64 build from " .. redist_url .. " yourself", 1, true), message)
assert(#S.commands == 0, "php.exe is not run when the runtime is missing")
assert(S.binary[installer] == nil, "no installer may be written when the download fails")
assert(S.files[path .. "\\php.ini"] == nil, "nothing may be written when the download fails")
print("Windows reports a runtime that cannot be downloaded, with the link to install it")

-- An installer that Microsoft did not sign is not run, and it is removed.
reset({ registered = false, redist_exit = 100 })
message = error_of(function()
    post_install(path)
end)
assert(message:find("is not signed by Microsoft, so it was not run", 1, true), message)
assert(#S.commands == 1, "php.exe is not checked after an installer that did not run")
assert(contains(S.removed, installer), "the unsigned installer is removed")
assert(S.files[path .. "\\php.ini"] == nil, "nothing may be written for an unsigned installer")
print("Windows does not run a runtime installer that Microsoft did not sign")

-- When Windows does not start the installer, the install says so and gives the link.
reset({ registered = false, redist_exit = 101 })
message = error_of(function()
    post_install(path)
end)
assert(message:find("Windows did not start the Visual C++ Redistributable installer", 1, true), message)
assert(message:find(redist_url, 1, true), message)
assert(S.files[path .. "\\php.ini"] == nil, "nothing may be written when the installer did not start")
print("Windows reports an installer that it did not start")

-- When PowerShell itself fails, the install says so, rather than naming an installer code.
reset({ registered = false, redist_exit = 102 })
message = error_of(function()
    post_install(path)
end)
assert(message:find("PowerShell could not check or start the Visual C++ Redistributable installer", 1, true), message)
assert(message:find(redist_url, 1, true), message)
assert(S.files[path .. "\\php.ini"] == nil, "nothing may be written when PowerShell fails")
print("Windows reports a PowerShell failure apart from the installer's exit code")

-- Any other exit code of the installer fails the install with that code.
reset({ registered = false, redist_exit = 1603 })
message = error_of(function()
    post_install(path)
end)
assert(message:find("installer exited with code 1603", 1, true), message)
assert(message:find(redist_url, 1, true), message)
assert(S.files[path .. "\\php.ini"] == nil, "nothing may be written when the installer fails")
print("Windows reports a runtime installer that fails")

-- Exit 3010 means the runtime is installed and a restart is pending: php.exe is checked again.
-- os.execute reports this run as 1, as vfox does; only the status file says 3010.
reset({ registered = false, redist_exit = 3010, start_after_redist = 0 })
post_install(path)
assert(S.files[path .. "\\php.ini"] ~= nil, "php.ini is written when php.exe starts after a restart is pending")
print("Windows accepts a runtime install that asks for a restart")

-- If the batch file wrote no status, the install does not guess: it says so, and gives
-- the link to install the runtime by hand.
reset({ registered = false, redist_status_file = false })
message = error_of(function()
    post_install(path)
end)
assert(message:find("did not report how it ended", 1, true), message)
assert(message:find(redist_url, 1, true), message)
assert(S.files[path .. "\\php.ini"] == nil, "nothing may be written when the status is unknown")
print("Windows reports an installer run whose exit status cannot be read")

-- php.exe still does not start after the installer ran: the install stops before php.ini.
reset({ registered = false, redist_exit = 0, start_after_redist = 1 })
message = error_of(function()
    post_install(path)
end)
assert(message:find("php.exe does not start", 1, true), message)
assert(#S.commands == 2, "php.exe is checked once, after the installer")
assert(S.files[path .. "\\php.ini"] == nil, "nothing may be written while php.exe does not start")
print("Windows stops when php.exe still does not start after the runtime install")

-- An x86 PHP needs the x86 Redistributable, and the x86 record of the registry.
RUNTIME.archType = "386"
reset({ registered = false })
post_install(path)
assert(S.queries[1]:find("VisualStudio\\14.0\\VC\\Runtimes\\X86", 1, true), S.queries[1])
assert(S.urls[1] == "https://aka.ms/vc14/vc_redist.x86.exe", S.urls[1])
assert(S.binary[path .. "\\vc_redist.x86.exe"] ~= nil, "the x86 installer is the one written")
RUNTIME.archType = nil
print("Windows installs the x86 Redistributable for x86 builds")

-- The Redistributable is backward compatible only: a runtime runs what the same or an older
-- Visual C++ toolset built. PHP 8.6 is built with Visual Studio 2026, toolset 14.51, and the
-- runtime that the plugin used to install, from the Visual Studio 2022 channel, is 14.44.
-- windows.php.net sends users of PHP 8.6 to the latest v14 Redistributable for that reason, and
-- the E2E suite found php.exe that did not start. The linker version in the PE header of
-- php.exe is the version of the toolset that built it, so the install reads it, and takes a
-- recorded runtime that is older for a missing one.
local function from_hex(hex)
    return (hex:gsub("%x%x", function(byte)
        return string.char(tonumber(byte, 16))
    end))
end

-- The first 0x130 bytes of php.exe from php-8.6.0-Win32-vs18-x64.zip: the DOS header, the PE
-- header at 0x110, and the linker version 14.51 (0e 33) after the optional header's magic.
local php_860 = from_hex(
    "4d5a90000300000004000000ffff0000b8000000000000004000000000000000"
        .. "0000000000000000000000000000000000000000000000000000000010010000"
        .. "0e1fba0e00b409cd21b8014ccd21546869732070726f6772616d2063616e6e6f"
        .. "742062652072756e20696e20444f53206d6f64652e0d0d0a2400000000000000"
        .. "74d624db30b74a8830b74a8830b74a8839cfd98824b74a88b93c4b8932b74a88"
        .. "b93cb78834b74a88b93c498934b74a88b93c4e893ab74a88b93c4f8924b74a88"
        .. "49364b8936b74a88943a4b8933b74a8830b74b882db64a88943a428936b74a88"
        .. "943a4a8931b74a88943ab58831b74a88943a488931b74a885269636830b74a88"
        .. "00000000000000000000000000000000504500006486060010fafc6a00000000"
        .. "00000000f00022000b020e3300bc0000"
)
assert(#php_860 == 0x130, #php_860)

-- A PE image reduced to what the install reads: the offset of the PE header at 0x3C, the "PE"
-- signature, the 20 bytes of the COFF header, and the optional header, which starts with its
-- magic (0x20b) and the linker version.
local function pe(major, minor, signature)
    local offset = 0x80
    local dos = "MZ" .. string.rep("\0", 0x3C - 2) .. string.char(offset, 0, 0, 0)
    return dos
        .. string.rep("\0", offset - #dos)
        .. (signature or "PE\0\0")
        .. string.rep("\0", 20)
        .. "\11\2"
        .. string.char(major, minor)
        .. string.rep("\0", 64)
end

-- Installs PHP on a machine, and reports whether the install ran the installer of the runtime.
local function runs_redist_installer(overrides)
    reset(overrides)
    post_install(path)
    return S.redist_ran
end

-- A PHP 8.6 build needs 14.51: an older runtime is installed again, the same or a newer one is kept.
assert(runs_redist_installer({ php_exe = php_860, runtime_minor = 44 }), "14.44 is older than 14.51")
assert(S.urls[1] == redist_url, S.urls[1])
assert(runs_redist_installer({ php_exe = php_860, runtime_minor = 50 }), "14.50 is older than 14.51")
assert(
    not runs_redist_installer({ php_exe = php_860, runtime_minor = 51 }),
    "14.51 is the runtime that PHP 8.6.0 needs"
)
assert(#S.urls == 2, "nothing is downloaded for a runtime that is new enough")
assert(not runs_redist_installer({ php_exe = php_860, runtime_minor = 52 }), "14.52 is newer than 14.51")
assert(runs_redist_installer({ php_exe = php_860, registered = false }), "a runtime that is not recorded is installed")
-- PHP 8.5 is built with Visual Studio 2022, toolset 14.44, and PHP 8.3 with 14.29.
assert(not runs_redist_installer({ php_exe = pe(14, 44), runtime_minor = 44 }), "14.44 runs what 14.44 built")
assert(runs_redist_installer({ php_exe = pe(14, 44), runtime_minor = 38 }), "14.38 is older than 14.44")
assert(not runs_redist_installer({ php_exe = pe(14, 29), runtime_minor = 44 }), "14.44 runs what 14.29 built")
print("Windows installs the runtime again when it is older than the toolset of php.exe")

-- What cannot be read leaves the old rule: a recorded runtime is taken as it is.
assert(not runs_redist_installer({ runtime_minor = 0 }), "no php.exe to read")
assert(not runs_redist_installer({ php_exe = "", runtime_minor = 0 }), "an empty php.exe")
assert(not runs_redist_installer({ php_exe = "MZ", runtime_minor = 0 }), "a file that stops inside the DOS header")
-- A linker that is not 14.x is no Visual C++ 14 toolset: the minor of 12.60 is not one to compare.
assert(not runs_redist_installer({ php_exe = pe(12, 60), runtime_minor = 44 }), "PHP 5.x is not built with toolset 14")
assert(runs_redist_installer({ php_exe = pe(14, 60), runtime_minor = 44 }), "the same bytes with a linker 14.60")
assert(
    not runs_redist_installer({ php_exe = "NOT A PE FILE" .. string.rep("\0", 300), runtime_minor = 0 }),
    "not a PE file"
)
-- An MZ file whose offset does not lead to the "PE" signature is not read at that offset.
assert(not runs_redist_installer({ php_exe = pe(14, 60, "XX\0\0"), runtime_minor = 44 }), "no PE signature")
-- A file that holds a PE header but does not start with MZ is no executable.
assert(not runs_redist_installer({ php_exe = "ZM" .. pe(14, 60):sub(3), runtime_minor = 44 }), "no MZ signature")
-- A runtime that records no version cannot be compared, so it is taken as it is. runtime_minor is
-- false, not nil, since a nil would leave the default in place. The version is also read from the
-- Version value, when the Minor value is missing.
assert(not runs_redist_installer({ php_exe = php_860, runtime_minor = false }), "no Minor and no Version")
assert(
    runs_redist_installer({
        php_exe = php_860,
        registry_text = "\r\n    Installed    REG_DWORD    0x1\r\n    Version    REG_SZ    v14.44.35211.00\r\n\r\n",
    }),
    "the version of the Version value is 14.44"
)
assert(not runs_redist_installer({
    php_exe = php_860,
    registry_text = "\r\n    Installed    REG_DWORD    0x1\r\n    Version    REG_SZ    v14.52.37029.00\r\n\r\n",
}), "the version of the Version value is 14.52")
-- A runtime that the registry marks as not installed is a missing one.
assert(
    runs_redist_installer({
        php_exe = php_860,
        registry_text = "\r\n    Installed    REG_DWORD    0x0\r\n    Minor    REG_DWORD    0x34\r\n\r\n",
    }),
    "Installed is 0"
)
print("Windows takes a recorded runtime as it is when php.exe or the version cannot be read")

-- The runtime that is older than php.exe needs gets its own words when it cannot be downloaded.
reset({ php_exe = php_860, runtime_minor = 44, redist_resp = { status_code = 503, body = "" } })
message = error_of(function()
    post_install(path)
end)
assert(
    message:find("is older than this PHP needs, and it could not be downloaded from " .. redist_url, 1, true),
    message
)
assert(not message:find("is not installed", 1, true), message)
print("Windows says that the runtime is too old when it cannot fetch the new one")

-- The runtime's installer is an executable. It is downloaded with http.download_file, which writes
-- the bytes as they arrive: mise's http.get decodes its body as UTF-8 text, which damages every
-- byte that is not valid UTF-8, and then the signature check refuses the installer.
reset({ registered = false })
post_install(path)
assert(#S.downloads == 1 and S.downloads[1].url == redist_url, "the runtime is downloaded to a file")
assert(S.downloads[1].filename == installer, S.downloads[1].filename)
assert(S.binary[installer] == "MZ\r\n\0", "the installer holds the bytes that were served")
for _, url in ipairs(S.gets) do
    assert(url ~= redist_url, "the runtime's installer is not fetched with http.get")
end
print("Windows downloads the runtime's installer with http.download_file")

-- A failed download stops the install, whichever way the runtime reports it: vfox returns the
-- reason, and mise raises it. A partial file is removed, and nothing else is written.
for _, raises in ipairs({ false, true }) do
    reset({ registered = false, download_raises = raises, redist_resp = { status_code = 503, body = "" } })
    message = error_of(function()
        post_install(path)
    end)
    assert(message:find("is not installed, and it could not be downloaded from " .. redist_url, 1, true), message)
    assert(message:find("(unexpected status 503)", 1, true), message)
    assert(
        not message:find("traceback", 1, true),
        "the traceback of a raised error is not part of the message: " .. message
    )
    assert(message:find("Install the x64 build from " .. redist_url .. " yourself", 1, true), message)
    assert(contains(S.removed, installer), "a partial download is removed")
    assert(#S.commands == 0 and S.files[path .. "\\php.ini"] == nil, "nothing runs after a failed download")
end
print("Windows reports a runtime download that fails, as vfox and as mise report it")

-- vfox before 0.4.0 has no http.download_file. Its http.get returns the bytes as they are.
local http = require("http")
local download_file = http.download_file
http.download_file = nil
reset({ registered = false })
post_install(path)
assert(S.gets[1] == redist_url and S.binary[installer] == "MZ\r\n\0", "the bytes of http.get are written as they are")
reset({ registered = false, redist_resp = { status_code = 503, body = "" } })
message = error_of(function()
    post_install(path)
end)
assert(message:find("could not be downloaded from " .. redist_url .. " (HTTP 503)", 1, true), message)
assert(S.binary[installer] == nil, "no installer is written when the download fails")
-- A request that fails outright gives the reason, without what the error carries after its first line.
reset({ registered = false, redist_get_error = "connection refused\nsecond line of the error" })
message = error_of(function()
    post_install(path)
end)
assert(message:find("could not be downloaded from " .. redist_url .. " (connection refused)", 1, true), message)
assert(not message:find("second line", 1, true), message)
http.download_file = download_file
print("Windows falls back to http.get for a vfox without http.download_file")

-- When php.exe cannot start with a runtime that is new enough, the install names the link of the
-- latest Redistributable, besides the repair.
reset({ php_exe = php_860, runtime_minor = 52, start_exit = 1 })
message = error_of(function()
    post_install(path)
end)
assert(message:find(redist_url, 1, true), message)
assert(message:find("repair the Redistributable from Apps & Features", 1, true), message)
print("Windows names the latest Redistributable when php.exe does not start")

-- composer.bat is what puts composer on the PATH. When it cannot be written, the install fails
-- like it does for every other file that it writes, and does not report a Composer that is not there.
reset({ fail_write = "composer.bat" })
message = error_of(function()
    post_install(path)
end)
assert(message:find("Failed to open file for writing", 1, true) and message:find("composer.bat", 1, true), message)
print("Windows fails the install when composer.bat cannot be written")

-- Lua on Windows opens a file in text mode unless its mode holds a "b", and a text-mode write
-- turns every LF into CRLF. mise runs plugins on that Lua. vfox runs them on gopher-lua, which
-- writes the bytes as they are, so the text writer of util looked right there. PHP hashes the
-- Composer installer on disk, and Composer publishes the sha384 of the installer as served, so
-- the file must hold the downloaded bytes. Here the real writers of util run on an io.open that
-- translates like Windows, and the hash check compares the file with the download. The hash
-- itself is PHP's: the check compares the bytes, which is what the hash stands for.
local disk = {}
local plain_open = io.open
io.open = function(filename, mode)
    mode = mode or "r"
    if mode:sub(1, 1) == "r" then
        return nil
    end
    local translate = not mode:find("b", 1, true)
    local pieces = {}
    local file = {}
    function file:write(data)
        if translate then
            data = data:gsub("\n", "\r\n")
        end
        table.insert(pieces, data)
        return self
    end
    function file:close()
        disk[filename] = table.concat(pieces)
        return true
    end
    return file
end
util.write_file, util.write_binary_file = real_write_file, real_write_binary_file
local setup = path .. "\\composer-setup.php"
reset({
    installer_body = "<?php\necho 'Composer';\n",
    verify = function()
        return disk[setup] == S.installer_body and 0 or 1
    end,
})
post_install(path)
assert(disk[setup] == "<?php\necho 'Composer';\n", "the installer on disk is the download, with no CR added")
-- The bat files are text, and a text-mode write is what they should get: cmd.exe reads CRLF.
assert(disk[path .. "\\composer_install.bat"] ~= nil, "the batch files are written too")
io.open = plain_open
print("Windows writes the Composer installer as the bytes that were downloaded")
