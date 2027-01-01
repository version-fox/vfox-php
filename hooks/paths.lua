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

local WINDOWS_LIBS = { "php8ts.lib", "php8.lib", "php7ts.lib", "php7.lib", "php5ts.lib", "php5.lib" }

local function exists(path)
    local file = io.open(path, "rb")
    if not file then
        return false
    end
    file:close()
    return true
end

--- Report the PHP header and Windows import-library directories for
--- `vfox include-path php` and `vfox lib-path php`. Only existing directories are returned.
--- @param ctx { path: string }
function PLUGIN:Paths(ctx)
    local paths = {}
    local include = ctx.path .. "/include/php"
    if exists(include .. "/main/php.h") then
        paths.include = include
    end
    if RUNTIME.osType == "windows" then
        for _, name in ipairs(WINDOWS_LIBS) do
            if exists(ctx.path .. "/dev/" .. name) then
                paths.lib = ctx.path .. "/dev"
                break
            end
        end
    end
    if next(paths) == nil then
        return nil
    end
    return { paths = paths }
end
