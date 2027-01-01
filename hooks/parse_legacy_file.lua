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

local util = require("util")

--- Turns the bytes of the file into text. Windows PowerShell 5.1 writes UTF-16 with
--- `>`, and a UTF-8 file may start with a byte order mark. A version is ASCII, so any
--- other UTF-16 character becomes a "?", which no version holds.
local function decode(content)
    local bom = content:sub(1, 2)
    if bom ~= "\255\254" and bom ~= "\254\255" then
        return (content:gsub("^\239\187\191", ""))
    end
    local little_endian = bom == "\255\254"
    return (
        content:sub(3):gsub("(.)(.)", function(first, second)
            local low, high = first, second
            if not little_endian then
                low, high = second, first
            end
            return high:byte() == 0 and low:byte() < 128 and low or "?"
        end)
    )
end

--- Returns the first word of the first line that is not blank, as phpenv reads the file.
local function read_request(filepath)
    local file = io.open(filepath, "rb")
    if not file then
        return nil
    end
    local content = file:read("*a") or ""
    file:close()
    for line in decode(content):gmatch("[^\r\n]+") do
        local request = line:match("^%s*(%S+)")
        if request then
            return request
        end
    end
    return nil
end

--- Selects the installed PHP that a .php-version file of phpenv names. A full name is
--- taken as it is, and a line or a major takes its newest plain build, as in PreUse.
--- `system` and a version that is not installed select nothing. With the strategy
--- latest_installed, a version that is not installed gives the newest plain build that
--- is. latest_available does the same as the default: this hook runs at the prompt, so
--- it does not fetch the release list. mise gets the request as written: it matches it
--- against what it has installed, and its getInstalledVersions returns every release.
function PLUGIN:ParseLegacyFile(ctx)
    local request = read_request(ctx.filepath)
    if not request or not request:match("^%d") then
        return {}
    end
    -- mise passes args to this hook, and vfox does not.
    if ctx.args then
        return { version = request }
    end
    -- A plain call: vfox 1.x rejects the extra argument of ctx:getInstalledVersions().
    local names = ctx.getInstalledVersions() or {}
    for _, name in ipairs(names) do
        if name == request then
            return { version = name }
        end
    end
    local version = util.newest_plain_build(names, request)
    if not version and ctx.strategy == "latest_installed" then
        version = util.newest_plain_build(names)
    end
    return { version = version }
end
