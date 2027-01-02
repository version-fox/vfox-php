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

-- The Detect hook: which PHP installs are found, how they are named, and which
-- are left alone. The file system, the PATH and the commands that probe a PHP are
-- faked, so this runs on any host.
package.path = "./lib/?.lua;" .. package.path
PLUGIN = {}
RUNTIME = { osType = "linux", pluginDirPath = "/home/test/.version-fox/plugin/php" }
local detect = require("detect_php")

-- The fakes and the test share these tables, and only their fields change: the
-- Lua runtime used here does not see a local that a function has rebound.
local S = { env = {}, files = {}, dirs = {}, which = {}, probes = {}, links = {} }

-- Paths are compared with forward slashes, so that Windows paths can be written
-- with backslashes in the test.
local function norm(path)
    return (path:gsub("\\", "/"))
end

os.getenv = function(name)
    return S.env[name]
end

io.open = function(path)
    if S.files[norm(path)] then
        return {
            close = function()
                return true
            end,
        }
    end
    return nil
end

-- Answers the commands detect_php runs: the PATH lookup, the directory listings,
-- the targets of links, and `php -v` for the PHP executables.
io.popen = function(command)
    local lines = {}
    if command:find("command -v php", 1, true) or command:find("where php", 1, true) then
        lines = S.which
    elseif command:match("^ls %-1 '(.-)'") then
        lines = S.dirs[norm(command:match("^ls %-1 '(.-)'"))] or {}
    elseif command:match('^dir /b /ad "(.-)"') then
        lines = S.dirs[norm(command:match('^dir /b /ad "(.-)"'))] or {}
    elseif command:match("^readlink '(.-)'") then
        lines = { S.links[command:match("^readlink '(.-)'")] }
    elseif command:find(" -n -r ", 1, true) then
        local paths = {}
        for hex in command:gmatch("hex2bin%('(%x+)'%)") do
            local path = hex:gsub("..", function(pair)
                return string.char(tonumber(pair, 16))
            end)
            table.insert(paths, norm(path))
        end
        local left, right = S.realpaths[paths[1]], S.realpaths[paths[2]]
        if left and right then
            lines = { left, right }
        end
    elseif command:match("^powershell%.exe ") then
        local bytes = {}
        for byte in command:match("%[byte%[%]%]%(([%d,]+)%)"):gmatch("%d+") do
            table.insert(bytes, string.char(assert(tonumber(byte))))
        end
        lines = { S.links[table.concat(bytes)] }
    else
        local exe = command:match("^'(.-)' %-v") or command:match('^""(.-)" %-v')
        if exe then
            lines = S.probes[norm(exe)] or {}
        end
    end
    -- Like vfox's io.popen on Windows, the handle has read and close, and no lines:
    -- a command's output is read whole.
    local output = ""
    if #lines > 0 then
        output = table.concat(lines, "\n") .. "\n"
    end
    local consumed = false
    return {
        read = function(_, format)
            assert(format == "*a", "the whole output is read: " .. tostring(format))
            if consumed then
                return ""
            end
            consumed = true
            return output
        end,
        close = function()
            return true
        end,
    }
end

local function scene(opts)
    RUNTIME.osType = opts.os
    RUNTIME.pluginDirPath = opts.pluginDirPath or "/home/test/.version-fox/plugin/php"
    S.env = opts.env or {}
    S.files, S.dirs, S.which, S.probes = {}, {}, opts.which or {}, {}
    S.links = opts.links or {}
    S.realpaths = {}
    for path, physical in pairs(opts.realpaths or {}) do
        S.realpaths[norm(path)] = physical
    end
    for _, path in ipairs(opts.files or {}) do
        S.files[norm(path)] = true
    end
    for dir, names in pairs(opts.dirs or {}) do
        S.dirs[norm(dir)] = names
    end
    for exe, lines in pairs(opts.probes or {}) do
        S.probes[norm(exe)] = lines
    end
end

local function expect_count(list, want)
    assert(#list == want, string.format("found %d installs, want %d", #list, want))
end

local function expect_found(list, version, path, note)
    local hit
    for _, item in ipairs(list) do
        if item.version == version then
            hit = item
        end
    end
    assert(hit ~= nil, "no install named " .. version)
    assert(hit.path == path, version .. " is at " .. tostring(hit.path) .. ", want " .. path)
    assert(hit.note == note, version .. " has note " .. tostring(hit.note) .. ", want " .. note)
end

-- Names follow the plugin's own: an NTS build on Windows and a ZTS build elsewhere
-- carry a suffix, the other kind has none.
RUNTIME.osType = "linux"
assert(detect.version_name({ version = "8.4.5", ts = "NTS" }) == "8.4.5")
assert(detect.version_name({ version = "8.4.5", ts = "ZTS" }) == "8.4.5-zts")
assert(detect.version_name({ version = "8.4.5" }) == "8.4.5")
RUNTIME.osType = "windows"
assert(detect.version_name({ version = "8.4.5", ts = "NTS" }) == "8.4.5-nts")
assert(detect.version_name({ version = "8.4.5", ts = "ZTS" }) == "8.4.5")
RUNTIME.osType = "linux"
print("version names follow the plugin's own names")

-- Homebrew kegs: php and php@X.Y are installs, and the other kegs are not probed.
scene({
    os = "darwin",
    env = { HOME = "/Users/test" },
    dirs = { ["/opt/homebrew/opt"] = { "openssl", "php", "php@8.3" } },
    files = {
        "/opt/homebrew/opt/php/bin/php",
        "/opt/homebrew/opt/php@8.3/bin/php",
    },
    probes = {
        ["/opt/homebrew/opt/php/bin/php"] = { "PHP 8.5.12 (cli) (built: Nov 10 2026 10:00:00) (NTS)" },
        ["/opt/homebrew/opt/php@8.3/bin/php"] = { "PHP 8.3.6 (cli) (built: Mar 1 2026 10:00:00) (NTS)" },
    },
})
local list = detect.find_all()
expect_count(list, 2)
expect_found(list, "8.3.6", "/opt/homebrew/opt/php@8.3", "installed by Homebrew")
expect_found(list, "8.5.12", "/opt/homebrew/opt/php", "installed by Homebrew")
print("Homebrew kegs on macOS are found by their php and php@X.Y names")

-- A PHP under /opt is an install when its folder name starts with php, and a
-- ZTS build on Linux is named with -zts.
scene({
    os = "linux",
    env = { HOME = "/home/test" },
    dirs = { ["/opt"] = { "notes", "php-8.4" } },
    files = { "/opt/php-8.4/bin/php", "/opt/notes/bin/php" },
    probes = {
        ["/opt/php-8.4/bin/php"] = { "PHP 8.4.5 (cli) (built: Jan 1 2026 10:00:00) (ZTS)" },
        ["/opt/notes/bin/php"] = { "PHP 9.0.0 (cli) (built: Jan 1 2026 10:00:00) (NTS)" },
    },
})
list = detect.find_all()
expect_count(list, 1)
expect_found(list, "8.4.5-zts", "/opt/php-8.4", "installed under /opt")
print("a php folder under /opt is found, and a ZTS build is named with -zts")

-- The PHP that the PATH names under a shared directory is not linked: /usr would
-- link the whole system.
scene({
    os = "linux",
    env = { HOME = "/home/test" },
    which = { "/usr/bin/php" },
    files = { "/usr/bin/php" },
    probes = { ["/usr/bin/php"] = { "PHP 8.3.6 (cli) (built: Mar 1 2026 10:00:00) (NTS)" } },
})
expect_count(detect.find_all(), 0)
print("a PHP under a shared system directory is not linked")

-- The PHP that the PATH names in a folder of its own is found.
scene({
    os = "linux",
    env = { HOME = "/home/test" },
    which = { "/srv/php-custom/bin/php" },
    files = { "/srv/php-custom/bin/php" },
    probes = { ["/srv/php-custom/bin/php"] = { "PHP 8.2.28 (cli) (built: Mar 1 2026 10:00:00) (NTS)" } },
})
list = detect.find_all()
expect_count(list, 1)
expect_found(list, "8.2.28", "/srv/php-custom", "on PATH")
print("a PHP on the PATH in its own folder is found")

-- The hook returns what find_all finds.
scene({
    os = "linux",
    env = { HOME = "/home/test" },
    which = { "/srv/php-custom/bin/php" },
    files = { "/srv/php-custom/bin/php" },
    probes = { ["/srv/php-custom/bin/php"] = { "PHP 8.2.28 (cli) (built: Mar 1 2026 10:00:00) (NTS)" } },
})
dofile("hooks/detect.lua")
expect_count(PLUGIN:Detect({}), 1)
print("the Detect hook returns the installs")

-- Installs that vfox manages are never reported: those under VFOX_HOME, and those
-- under a .vfox folder of a project.
scene({
    os = "linux",
    env = { HOME = "/home/test", VFOX_HOME = "/home/test/.version-fox" },
    which = {
        "/home/test/.version-fox/cache/php/v-8.5.12/php-8.5.12/bin/php",
        "/home/test/project/.vfox/sdks/php/bin/php",
    },
    files = {
        "/home/test/.version-fox/cache/php/v-8.5.12/php-8.5.12/bin/php",
        "/home/test/project/.vfox/sdks/php/bin/php",
    },
    probes = {
        ["/home/test/.version-fox/cache/php/v-8.5.12/php-8.5.12/bin/php"] = { "PHP 8.5.12 (cli) (NTS)" },
        ["/home/test/project/.vfox/sdks/php/bin/php"] = { "PHP 8.5.12 (cli) (NTS)" },
    },
})
expect_count(detect.find_all(), 0)
print("installs that vfox manages are not reported")

-- Scoop keeps each version in its own folder, and current is a link to one of
-- them: the version is reported once, with the first path.
scene({
    os = "windows",
    env = { USERPROFILE = "C:\\Users\\test" },
    dirs = { ["C:\\Users\\test\\scoop\\apps\\php"] = { "8.4.5", "current" } },
    files = {
        "C:\\Users\\test\\scoop\\apps\\php\\8.4.5\\php.exe",
        "C:\\Users\\test\\scoop\\apps\\php\\current\\php.exe",
    },
    probes = {
        ["C:\\Users\\test\\scoop\\apps\\php\\8.4.5\\php.exe"] = {
            "PHP 8.4.5 (cli) (built: Jan 1 2026 10:00:00) (NTS Visual C++ 2022 x64)",
        },
        ["C:\\Users\\test\\scoop\\apps\\php\\current\\php.exe"] = {
            "PHP 8.4.5 (cli) (built: Jan 1 2026 10:00:00) (NTS Visual C++ 2022 x64)",
        },
    },
})
list = detect.find_all()
expect_count(list, 1)
expect_found(list, "8.4.5-nts", "C:\\Users\\test\\scoop\\apps\\php\\8.4.5", "installed by Scoop")
print("Scoop apps are found, and a version is reported once")

-- mise keeps a folder per version, and links such as 8, 8.3 and latest that it moves
-- to the newest one. The version is reported with its own folder, not with a link,
-- also when the PATH names a link or a link leads to another link.
local mise = "/home/test/.local/share/mise/installs/php"
local php_8_3_25 = { "PHP 8.3.25 (cli) (built: Aug 28 2025 10:00:00) (NTS)" }
local php_8_3_26 = { "PHP 8.3.26 (cli) (built: Sep 25 2025 10:00:00) (NTS)" }
scene({
    os = "linux",
    env = { HOME = "/home/test" },
    which = { mise .. "/8/bin/php" },
    dirs = { [mise] = { "8", "8.3", "8.3.25", "8.3.26", "latest" } },
    links = {
        [mise .. "/8"] = mise .. "/8.3",
        [mise .. "/8.3"] = "./8.3.26/",
        [mise .. "/latest"] = mise .. "/8.3.26/",
    },
    files = {
        mise .. "/8/bin/php",
        mise .. "/8.3/bin/php",
        mise .. "/8.3.25/bin/php",
        mise .. "/8.3.26/bin/php",
        mise .. "/latest/bin/php",
    },
    probes = {
        [mise .. "/8/bin/php"] = php_8_3_26,
        [mise .. "/8.3/bin/php"] = php_8_3_26,
        [mise .. "/8.3.25/bin/php"] = php_8_3_25,
        [mise .. "/8.3.26/bin/php"] = php_8_3_26,
        [mise .. "/latest/bin/php"] = php_8_3_26,
    },
})
list = detect.find_all()
expect_count(list, 2)
expect_found(list, "8.3.25", mise .. "/8.3.25", "installed by mise")
expect_found(list, "8.3.26", mise .. "/8.3.26", "installed by mise")
print("mise's version links are resolved to the folder of the version")

-- An override replaces the Unix default, including on macOS.
for _, platform in ipairs({ "linux", "darwin" }) do
    local root = "/some other data/installs/php"
    scene({
        os = platform,
        env = { HOME = "/home/test", MISE_DATA_DIR = "/some other data" },
        dirs = { [root] = { "8.3.26" }, [mise] = { "8.3.25" } },
        files = { root .. "/8.3.26/bin/php", mise .. "/8.3.25/bin/php" },
        probes = { [root .. "/8.3.26/bin/php"] = php_8_3_26, [mise .. "/8.3.25/bin/php"] = php_8_3_25 },
    })
    list = detect.find_all()
    expect_count(list, 1)
    expect_found(list, "8.3.26", root .. "/8.3.26", "installed by mise")
end

-- An alias also on PATH must not win over the release folder.
for _, data in ipairs({ "", "D:\\tool data" }) do
    local local_app = "C:\\Users\\test\\AppData\\Local"
    local root = (data == "" and local_app .. "\\mise" or data) .. "\\installs\\php"
    local names = { "8", "8.3", "8.3.26", "latest" }
    local files, probes = {}, {}
    for _, name in ipairs(names) do
        local exe = root .. "\\" .. name .. "\\php.exe"
        table.insert(files, exe)
        probes[exe] = { "PHP 8.3.26 (cli) (built: Sep 23 2025 18:11:37) (NTS Visual C++ 2019 x64)" }
    end
    scene({
        os = "windows",
        env = { USERPROFILE = "C:\\Users\\test", LOCALAPPDATA = local_app, MISE_DATA_DIR = data },
        dirs = { [root] = names },
        files = files,
        probes = probes,
        links = {
            [root .. "\\8"] = root .. "\\8.3",
            [root .. "\\8.3"] = root .. "\\8.3.26",
            [root .. "\\latest"] = root .. "\\8.3.26",
        },
        which = { root .. "\\8\\php.exe" },
    })
    list = detect.find_all()
    expect_count(list, 1)
    expect_found(list, "8.3.26-nts", root .. "\\8.3.26", "installed by mise")
end
print("mise data directory overrides and Windows version folders are respected")

-- The target mise writes uses the physical directory. Its spelling can differ
-- from MISE_DATA_DIR even when the release is a sibling of the alias. PHP may
-- also return the same directory with different casing on Windows.
local physical = [[D:\work\md\installs\php]]
for _, data in ipairs({ [[D:\work\\md]], [[D:\work\.\md]], [[D:\work\x\..\md]], [[D:\junction to md]], [[d:\WORK\MD]] }) do
    local root = data .. [[\installs\php]]
    local alias, release = root .. [[\8]], root .. [[\8.3.26]]
    for _, target_dir in ipairs({ physical, [[D:\other\installs\php]] }) do
        local external = target_dir ~= physical
        scene({
            os = "windows",
            env = { MISE_DATA_DIR = data },
            dirs = { [root] = { "8", "8.3.26" } },
            files = { alias .. [[\php.exe]], release .. [[\php.exe]] },
            probes = { [alias .. [[\php.exe]]] = php_8_3_26, [release .. [[\php.exe]]] = php_8_3_26 },
            links = { [alias] = target_dir .. [[\8.3.26]] },
            realpaths = { [root] = physical, [target_dir] = target_dir:upper() },
        })
        list = PLUGIN:Detect({})
        expect_count(list, 1)
        expect_found(list, "8.3.26-nts", external and alias or release, "installed by mise")
    end
end
print("Windows mise aliases use the physical parent and preserve external links with the same basename")

-- An alias on PATH is followed too when MISE_DATA_DIR spells the data folder
-- another way. Otherwise it sorts before the release and is the one linked.
do
    local root, view = [[D:\work\md\installs\php]], [[D:\work\view\installs\php]]
    local files, probes = {}, {}
    for _, home in ipairs({ root .. [[\8]], root .. [[\8.3.26]], view .. [[\8]], view .. [[\8.3.26]] }) do
        table.insert(files, home .. [[\php.exe]])
        probes[home .. [[\php.exe]]] = php_8_3_26
    end
    scene({
        os = "windows",
        env = { MISE_DATA_DIR = [[D:\work\view]] },
        dirs = { [view] = { "8", "8.3.26" } },
        files = files,
        probes = probes,
        links = { [root .. [[\8]]] = root .. [[\8.3.26]], [view .. [[\8]]] = root .. [[\8.3.26]] },
        realpaths = { [root] = root, [view] = root },
        which = { root .. [[\8\php.exe]] },
    })
    list = detect.find_all()
    expect_count(list, 1)
    expect_found(list, "8.3.26-nts", root .. [[\8.3.26]], "on PATH")
end
print("a mise alias on PATH is followed when the data folder is spelled another way")

-- A linked mise version can point outside the data directory. The alias itself
-- must be kept, and a real directory named with a major/minor version must not
-- be skipped either.
for _, name in ipairs({ "8", "8.3", "latest" }) do
    local root = "D:\\tool data\\installs\\php"
    local linked = root .. "\\" .. name
    local exe = linked .. "\\php.exe"
    for _, target in ipairs({ "D:\\own php", false }) do
        scene({
            os = "windows",
            env = { USERPROFILE = "C:\\Users\\test", MISE_DATA_DIR = "D:\\tool data" },
            dirs = { [root] = { name } },
            links = { [linked] = target or nil },
            files = { exe },
            probes = { [exe] = php_8_3_26 },
            which = { exe },
        })
        list = detect.find_all()
        expect_count(list, 1)
        expect_found(list, "8.3.26-nts", linked, "installed by mise")
    end
end
print("mise linked installations and regular version directories are kept on Windows")

-- mise expands a leading tilde in its data directory.
for _, opts in ipairs({
    { os = "linux", home = "/home/test", data = "~/mdt", root = "/home/test/mdt/installs/php" },
    { os = "darwin", home = "/Users/test", data = "~/mdt", root = "/Users/test/mdt/installs/php" },
    { os = "linux", home = "/home/test", data = "~", root = "/home/test/installs/php" },
    { os = "windows", home = "C:\\Users\\test", data = "~\\mdt", root = "C:\\Users\\test\\mdt\\installs\\php" },
    { os = "windows", home = "C:\\Users\\test", data = "~/mdt", root = "C:\\Users\\test\\mdt\\installs\\php" },
    { os = "windows", home = "C:\\Users\\test", data = "~", root = "C:\\Users\\test\\installs\\php" },
}) do
    local win = opts.os == "windows"
    local path = opts.root .. (win and "\\8.3.26" or "/8.3.26")
    local exe = path .. (win and "\\php.exe" or "/bin/php")
    scene({
        os = opts.os,
        env = { HOME = opts.home, USERPROFILE = opts.home, MISE_DATA_DIR = opts.data },
        dirs = { [opts.root] = { "8.3.26" } },
        files = { exe },
        probes = { [exe] = php_8_3_26 },
    })
    list = detect.find_all()
    expect_count(list, 1)
    expect_found(list, win and "8.3.26-nts" or "8.3.26", path, "installed by mise")
end
print("mise's tilde-prefixed data directory is expanded")

-- A link that leads out of its folder is the install as its manager names it, so it is
-- kept: Homebrew's opt links lead into the Cellar, and `mise link` to a folder elsewhere.
scene({
    os = "darwin",
    env = { HOME = "/home/test" },
    dirs = {
        ["/opt/homebrew/opt"] = { "php" },
        [mise] = { "8.3.26" },
    },
    links = {
        ["/opt/homebrew/opt/php"] = "../Cellar/php/8.5.12",
        [mise .. "/8.3.26"] = "/srv/php",
    },
    files = { "/opt/homebrew/opt/php/bin/php", mise .. "/8.3.26/bin/php" },
    probes = {
        ["/opt/homebrew/opt/php/bin/php"] = { "PHP 8.5.12 (cli) (built: Nov 10 2026 10:00:00) (NTS)" },
        [mise .. "/8.3.26/bin/php"] = php_8_3_26,
    },
})
list = detect.find_all()
expect_count(list, 2)
expect_found(list, "8.5.12", "/opt/homebrew/opt/php", "installed by Homebrew")
expect_found(list, "8.3.26", mise .. "/8.3.26", "installed by mise")
print("a link that leads out of its folder is kept")

-- The Scoop shims only forward to the install, so they are not linked.
scene({
    os = "windows",
    env = { USERPROFILE = "C:\\Users\\test" },
    which = { "C:\\Users\\test\\scoop\\shims\\php.exe" },
    files = { "C:\\Users\\test\\scoop\\shims\\php.exe" },
    probes = { ["C:\\Users\\test\\scoop\\shims\\php.exe"] = { "PHP 8.4.5 (cli) (NTS Visual C++ 2022 x64)" } },
})
expect_count(detect.find_all(), 0)
print("shims are not linked")

-- XAMPP keeps PHP at the root of its folder, and a TS build has no suffix on
-- Windows.
scene({
    os = "windows",
    env = { USERPROFILE = "C:\\Users\\test" },
    files = { "C:\\xampp\\php\\php.exe" },
    probes = {
        ["C:\\xampp\\php\\php.exe"] = { "PHP 8.3.6 (cli) (built: Mar 1 2026 10:00:00) (ZTS Visual C++ 2019 x64)" },
    },
})
list = detect.find_all()
expect_count(list, 1)
expect_found(list, "8.3.6", "C:\\xampp\\php", "installed by XAMPP")
print("XAMPP is found, and a TS build has no suffix on Windows")

-- A PHP that does not answer `php -v` is not an install.
scene({
    os = "windows",
    env = { USERPROFILE = "C:\\Users\\test" },
    files = { "C:\\php\\php.exe" },
    probes = {},
})
expect_count(detect.find_all(), 0)
print("a PHP that does not answer is not reported")

print("Detect hook tests passed")
