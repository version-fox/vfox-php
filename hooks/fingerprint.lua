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

local function hex(bytes)
    return (bytes:gsub(".", function(char)
        return string.format("%02x", string.byte(char))
    end))
end

local function read_tail(path, length)
    local file = io.open(path, "rb")
    if not file then
        return nil
    end
    local position = file:seek("end", -length)
    local data = position and file:read("*a") or nil
    file:close()
    return data
end

local function read_text(path)
    local file = io.open(path, "rb")
    if not file then
        return nil
    end
    local data = file:read("*a")
    file:close()
    return data
end

--- Record the bundled Composer signature and PHP header version for `vfox doctor`.
--- A missing file leaves its fact out.
--- @param ctx { path: string }
function PLUGIN:Fingerprint(ctx)
    local facts = {}
    local composer = ctx.path .. "/bin/composer"
    if RUNTIME.osType == "windows" then
        composer = ctx.path .. "/composer.phar"
    end
    local tail = read_tail(composer, 72)
    if tail and #tail == 72 and tail:sub(69, 72) == "GBMB" then
        facts.composer = hex(tail:sub(1, 64))
    end
    local header = read_text(ctx.path .. "/include/php/main/php_version.h")
    if header then
        local version = header:match('#define%s+PHP_VERSION%s+"([^"]+)"')
        if version then
            facts.php = version
        end
    end
    if next(facts) == nil then
        return nil
    end
    return { facts = facts }
end
