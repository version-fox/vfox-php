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
dofile("hooks/paths.lua")

local root = "/tmp/php"
local function call(os_type, existing)
    RUNTIME.osType = os_type
    local real_open = io.open
    io.open = function(path, mode)
        if existing[path] then
            return { close = function() end }
        end
        return real_open(path, mode)
    end
    local ok, result = pcall(function()
        return PLUGIN:Paths({ path = root })
    end)
    io.open = real_open
    if not ok then
        error(result)
    end
    return result
end

local linux = call("linux", { [root .. "/include/php/main/php.h"] = true })
assert(linux ~= nil and linux.paths.include == root .. "/include/php" and linux.paths.lib == nil)

local windows = call("windows", {
    [root .. "/include/php/main/php.h"] = true,
    [root .. "/dev/php8ts.lib"] = true,
})
assert(windows ~= nil and windows.paths.include == root .. "/include/php" and windows.paths.lib == root .. "/dev")

local nts = call("windows", { [root .. "/dev/php8.lib"] = true })
assert(nts ~= nil and nts.paths.lib == root .. "/dev" and nts.paths.include == nil)
assert(call("windows", {}) == nil)
assert(call("linux", { [root .. "/dev/php8ts.lib"] = true }) == nil)

print("PASS: Paths reports existing PHP header and Windows import-library directories")
