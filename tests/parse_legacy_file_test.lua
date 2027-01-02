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
RUNTIME = { osType = "linux", archType = "amd64" }
dofile("metadata.lua")
assert(#PLUGIN.legacyFilenames == 1 and PLUGIN.legacyFilenames[1] == ".php-version", "vfox looks for .php-version")
dofile("hooks/parse_legacy_file.lua")

local path = os.tmpname()

--- Writes the content to a file and returns the version the hook selects for it.
local function parse(content, installed, strategy)
    local file = assert(io.open(path, "wb"))
    file:write(content)
    file:close()
    local result = PLUGIN:ParseLegacyFile({
        filename = ".php-version",
        filepath = path,
        strategy = strategy or "specified",
        getInstalledVersions = function(...)
            assert(select("#", ...) == 0, "vfox 1.x takes no argument here")
            return installed
        end,
    })
    return result.version
end

local function utf16(text, little_endian)
    local encoded = text:gsub(".", little_endian and "%0\000" or "\000%0")
    return (little_endian and "\255\254" or "\254\255") .. encoded
end

local linux = { "8.5.1", "8.4.9", "8.4.14", "8.4.15-zts", "7.4.33" }

assert(parse("8.4.9\n", linux) == "8.4.9", "a full version is used as it is")
assert(parse("8.4.15-zts\n", linux) == "8.4.15-zts", "so is the name of another build")
assert(parse("8.4\n", linux) == "8.4.14", "a line takes its newest plain build, by number")
assert(parse("8\n", linux) == "8.5.1", "so does a major")
assert(parse("8.4", linux) == "8.4.14", "no line break at the end")
print("a version selects the installed PHP")

assert(parse("\n  \r\n\t8.4 \r\n7.4\r\n", linux) == "8.4.14", "the first line that is not blank counts")
assert(parse("\239\187\1918.4\n", linux) == "8.4.14", "UTF-8 with a byte order mark")
assert(parse(utf16("8.4\r\n", true), linux) == "8.4.14", "UTF-16 LE, as Windows PowerShell writes it")
assert(parse(utf16("8.4\r\n", false), linux) == "8.4.14", "UTF-16 BE")
assert(parse("\255\2548\0.\0004\1", linux) == nil, "a UTF-16 character that is not ASCII is no digit")
print("blank lines, line breaks and encodings are read")

for _, strategy in ipairs({ "specified", "latest_available", "latest_installed" }) do
    assert(parse("8.4.9 # pinned\n", linux, strategy) == "8.4.9", "only the first word counts, as in phpenv")
    assert(parse("8.4.9 7.4.33\n", linux, strategy) == "8.4.9", "a second version is left out")
    assert(parse("8.4\t# line\n", linux, strategy) == "8.4.14", "a line may have a comment too")
end
print("only the first word of the line is read")

for _, strategy in ipairs({ "specified", "latest_available", "latest_installed" }) do
    assert(parse("", linux, strategy) == nil, "an empty file selects nothing")
    assert(parse("\n \n", linux, strategy) == nil, "a blank file selects nothing")
    assert(parse("system\n", linux, strategy) == nil, "system selects nothing")
    assert(parse("8.4\n", {}, strategy) == nil, "nothing is installed")
    assert(parse("8.4\n", linux, strategy) == "8.4.14", "an installed line is the same for every strategy")
end
for _, strategy in ipairs({ "specified", "latest_available" }) do
    assert(parse("8.4.1\n", linux, strategy) == nil, "8.4.1 is not installed, and is not taken from 8.4.14")
    assert(parse("8.4.15\n", linux, strategy) == nil, "8.4.15 is not taken from 8.4.15-zts")
    assert(parse("8.3\n", linux, strategy) == nil, "8.3 is not installed")
end
assert(parse("8.3\n", linux, "latest_installed") == "8.5.1", "latest_installed falls back to the newest plain build")
assert(parse("8.3\n", { "8.4.15-zts" }, "latest_installed") == nil, "and never to a build of another type")
print("what is not installed selects nothing, unless the strategy is latest_installed")

--- Returns what the hook selects under mise, which passes args and lists every release.
local function parse_mise(content)
    local file = assert(io.open(path, "wb"))
    file:write(content)
    file:close()
    return PLUGIN:ParseLegacyFile({
        args = {},
        filename = ".php-version",
        filepath = path,
        getInstalledVersions = function()
            error("under mise this fetches the release list")
        end,
    }).version
end
assert(parse_mise("8.4 # line\n") == "8.4", "mise matches a line itself")
assert(parse_mise("8.4.14\n") == "8.4.14", "and a full version")
assert(parse_mise("system\n") == nil, "system selects nothing under mise too")
print("mise gets the request as written")

os.remove(path)
assert(PLUGIN:ParseLegacyFile({ filepath = path }).version == nil, "a file that cannot be read selects nothing")
