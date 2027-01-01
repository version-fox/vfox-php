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
RUNTIME = { osType = "linux" }
dofile("hooks/fingerprint.lua")

local root = "/tmp/php"
local function call(os_type, files)
    RUNTIME.osType = os_type
    local real_open = io.open
    io.open = function(path, mode)
        local content = files[path]
        if content == nil then
            return real_open(path, mode)
        end
        local tail = nil
        return {
            seek = function(_, whence, offset)
                if whence == "end" and offset then
                    tail = content:sub(#content + offset + 1)
                    return #tail
                end
                return 0
            end,
            read = function(_, pattern)
                if pattern == "*a" then
                    return tail or content
                end
                return nil
            end,
            close = function() end,
        }
    end
    local ok, result = pcall(function()
        return PLUGIN:Fingerprint({ path = root })
    end)
    io.open = real_open
    if not ok then
        error(result)
    end
    return result
end

local signature = string.rep("A", 64)
local composer = signature .. "\0\0\0\0GBMB"
local header = '#define PHP_VERSION "8.4.14"\n'
local linux = call("linux", {
    [root .. "/bin/composer"] = composer,
    [root .. "/include/php/main/php_version.h"] = header,
})
assert(linux ~= nil and linux.facts.composer == string.rep("41", 64) and linux.facts.php == "8.4.14")

local windows = call("windows", { [root .. "/composer.phar"] = composer })
assert(windows ~= nil and windows.facts.composer == string.rep("41", 64) and windows.facts.php == nil)
assert(call("linux", { [root .. "/composer.phar"] = composer }) == nil)
assert(call("linux", { [root .. "/bin/composer"] = "not a phar" }) == nil)
assert(call("linux", {}) == nil)

print("PASS: Fingerprint records Composer and PHP header versions")
