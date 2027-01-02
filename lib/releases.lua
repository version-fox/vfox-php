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
local json = require("json")
local html = require("html")
local util = require("util")
local releases = {}

local function fetch(url)
    local response, err = http.get({ url = url })
    if err ~= nil or response == nil then
        error("Failed to fetch PHP releases from " .. url .. ": " .. tostring(err or "empty response"))
    end
    if response.status_code ~= 200 then
        error("Failed to fetch PHP releases from " .. url .. ": HTTP " .. tostring(response.status_code))
    end
    return response.body
end

local function sort(result)
    table.sort(result, function(a, b)
        local order = util.compare_versions(a.version:match("^[%d.]+"), b.version:match("^[%d.]+"))
        if order ~= 0 then
            return order > 0
        end
        -- Plain versions are thread-safe on Windows; prefer them for latest.
        return a.version < b.version
    end)
    if #result == 0 then
        error("No PHP releases found for " .. RUNTIME.osType .. "/" .. RUNTIME.archType)
    end
    return result
end

local windows_current = "https://windows.php.net/downloads/releases/"

local function windows()
    local arch = ({ amd64 = "x64", ["386"] = "x86", arm64 = "arm64" })[RUNTIME.archType]
    if not arch then
        error("Unsupported PHP architecture: " .. tostring(RUNTIME.archType))
    end
    local result, seen = {}, {}
    -- Current releases win when the same version also exists in the archive.
    for _, base in ipairs({
        windows_current,
        windows_current .. "archives/",
    }) do
        html.parse(fetch(base)):find("a"):each(function(_, selection)
            local filename = (selection:attr("href") or ""):match("([^/]+)$") or ""
            local version, variant, fileArch =
                filename:match("^php%-(%d+%.%d+%.%d+)(.-)%-Win32%-[Vv][CcSs]%d+%-(%w+)%.zip$")
            if not version or fileArch ~= arch then
                return
            end
            -- Rebuilds are written before or after "nts": 8.5.12-1-nts and 8.5.12-nts-1.
            local rebuild = variant:match("^%-(%d+)$")
                or variant:match("^%-(%d+)%-nts$")
                or variant:match("^%-nts%-(%d+)$")
            if variant ~= "" and variant ~= "-nts" and not rebuild then
                return
            end
            local nts = variant:match("nts") ~= nil
            rebuild = tonumber(rebuild) or 0
            if util.compare_versions(version, "5.3.2") < 0 then
                return
            end
            version = version .. (nts and "-nts" or "")
            if not seen[version] then
                local entry = { version = version, url = base .. filename, note = nts and "NTS" or "TS" }
                seen[version] = { entry = entry, base = base, rebuild = rebuild }
                table.insert(result, entry)
            elseif seen[version].base == base and rebuild > seen[version].rebuild then
                seen[version].entry.url = base .. filename
                seen[version].rebuild = rebuild
            end
        end)
    end
    return sort(result)
end

-- Where a source tarball is downloaded from. php.net serves its releases from /distributions/,
-- except the oldest ones of PHP 5.3 to 5.5 (5.3.2 to 5.3.26, 5.4.0 to 5.4.21 and 5.5.0 to 5.5.4),
-- which only museum.php.net has: /distributions/ answers 404 for them. The release index lists
-- exactly those with an md5 and no sha256. The museum keeps a folder for each major version, as
-- php.net's own download links for it show.
local function download_url(version, file)
    if file.sha256 == nil and file.md5 ~= nil then
        return "https://museum.php.net/php" .. version:match("^%d+") .. "/" .. file.filename
    end
    return "https://www.php.net/distributions/" .. file.filename
end

local function source()
    local result, seen = {}, {}
    for _, major in ipairs({ 8, 7, 5 }) do
        local url = "https://www.php.net/releases/index.php?json&max=10000&version=" .. major
        local decoded = json.decode(fetch(url))
        if type(decoded) ~= "table" then
            error("Invalid PHP release index from " .. url)
        end
        for version, release in pairs(decoded) do
            if
                type(version) == "string"
                and version:match("^%d+%.%d+%.%d+$")
                and util.compare_versions(version, "5.3.2") >= 0
                and type(release) == "table"
                and type(release.source) == "table"
                and not seen[version]
            then
                for _, file in ipairs(release.source) do
                    if file.filename == "php-" .. version .. ".tar.gz" then
                        seen[version] = true
                        table.insert(result, {
                            version = version,
                            url = download_url(version, file),
                            sha256 = file.sha256,
                            md5 = file.md5,
                        })
                        break
                    end
                end
            end
        end
    end
    return sort(result)
end

-- The sha256 that windows.php.net publishes for a Windows build, as the 64 digits alone. Only the
-- folder of the current releases has a sha256sum.txt, so an archived build gives nil. A current build
-- whose sha256 cannot be read is an error: it must not install unchecked without a word. PreInstall
-- asks for the chosen build only, so that listing the releases needs no third request.
function releases.windows_sha256(url)
    local filename = url:sub(#windows_current + 1)
    if url:sub(1, #windows_current) ~= windows_current or filename:find("/", 1, true) then
        return nil
    end
    local sums = windows_current .. "sha256sum.txt"
    for line in fetch(sums):gmatch("[^\r\n]+") do
        local digest, name = line:match("^(%x+)%s+%*?(%S+)%s*$")
        if name == filename and #digest == 64 then
            return digest
        end
    end
    error("No sha256 for " .. filename .. " in " .. sums)
end

function releases.available()
    if RUNTIME.osType == "windows" then
        return windows()
    end
    return source()
end

return releases
