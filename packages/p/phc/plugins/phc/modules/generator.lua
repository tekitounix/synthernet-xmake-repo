-- plugins/phc/modules/generator.lua
--
-- packages.lua (schema v2) から xmake.lua を完全生成するエンジン。

local PLATFORM_MAP = {
    ["linux-aarch64"]    = {host = "linux",   arch_check = 'os.arch():find("arm64") or os.arch():find("aarch64")', order = 1},
    ["linux-armhf"]      = {host = "linux",   arch_check = 'os.arch():find("arm")',                                order = 2},
    ["linux-i586"]       = {host = "linux",   arch_check = 'os.arch():find("i[0-9]86") or os.arch() == "x86"',     order = 3},
    ["linux-x86_64"]     = {host = "linux",   arch_check = nil,                                                    order = 9},
    ["windows-x86"]      = {host = "windows", arch_check = 'os.arch() == "x86"',                                   order = 1},
    ["windows-x86_64"]   = {host = "windows", arch_check = nil,                                                    order = 9},
    ["windows-portable"] = {host = "windows", arch_check = nil,                                                    order = 9},
    ["macos-x86_64"]     = {host = "macosx",  arch_check = 'os.arch() ~= "arm64"',                                 order = 1},
    ["macos-arm64"]      = {host = "macosx",  arch_check = nil,                                                    order = 9},
    ["macos-universal"]  = {host = "macosx",  arch_check = nil,                                                    order = 9},
}

local function group_platforms_by_host(platform_ids)
    local groups = {}
    local host_order = {"linux", "windows", "macosx"}
    local seen = {}
    for _, pid in ipairs(platform_ids) do
        local pm = PLATFORM_MAP[pid]
        if pm then
            if not groups[pm.host] then
                groups[pm.host] = {}
            end
            table.insert(groups[pm.host], {id = pid, arch_check = pm.arch_check, order = pm.order})
            seen[pm.host] = true
        end
    end
    local ordered = {}
    for _, h in ipairs(host_order) do
        if seen[h] then
            table.sort(groups[h], function(a, b)
                if a.order ~= b.order then return a.order < b.order end
                return a.id < b.id
            end)
            table.insert(ordered, {host = h, platforms = groups[h]})
        end
    end
    return ordered
end

local function build_xmake_url_for_source(src, platform_id)
    local asset_template = src.assets and src.assets[platform_id]
    if not asset_template then return nil end

    local filename = asset_template:gsub("%%%(version%)", "$(version)"):gsub("%%%(mapped_version%)", "$(version)")

    if src.type == "github-release" then
        local tag = src.tag_pattern:gsub("%%%(version%)", "$(version)"):gsub("%%%(mapped_version%)", "$(version)")
        local url = format("https://github.com/%s/releases/download/%s/%s", src.repo, tag, filename)
        if src.fallback_tag_pattern then
            local fallback_tag = src.fallback_tag_pattern:gsub("%%%(version%)", "$(version)"):gsub("%%%(mapped_version%)", "$(version)")
            local fallback_url = format("https://github.com/%s/releases/download/%s/%s", src.repo, fallback_tag, filename)
            return url, fallback_url
        end
        return url
    elseif src.type == "http-direct" then
        local base = src.base_url:gsub("%%%(mapped_version%)", "$(version)"):gsub("%%%(version%)", "$(version)")
        return format("%s/%s", base, filename)
    end
    return nil
end

local function is_excluded(config, version, platform_id)
    if not config.exclusions then return false end
    local excl = config.exclusions[version]
    if not excl then return false end
    for _, pid in ipairs(excl) do
        if pid == platform_id then return true end
    end
    return false
end

local function version_map_code(config)
    if not config.version_map then return nil end
    import("provider")
    local lines = {}
    table.insert(lines, "    local version_map = {")
    local keys = {}
    for k, _ in pairs(config.version_map) do table.insert(keys, k) end
    table.sort(keys, function(a, b) return provider.version_cmp(a, b) > 0 end)
    for _, k in ipairs(keys) do
        table.insert(lines, format('        ["%s"] = "%s",', k, config.version_map[k]))
    end
    table.insert(lines, "    }")
    return (table.concat(lines, "\n"):gsub("%s+$", ""))
end

local _templates = {}

local function load_template(name)
    if _templates[name] then return _templates[name] end
    local mod = import("install_" .. name:gsub("%-", "_"))
    _templates[name] = mod
    return mod
end

function generate(pkg_name, config)
    local lines = {}
    local function emit(s, a1, a2, a3, a4)
        if a1 ~= nil then
            s = format(s, a1, a2, a3, a4)
        end
        table.insert(lines, s)
    end

    local meta = config.metadata or {}
    local ic = config.install_config or {}

    emit('package("%s")', pkg_name)
    emit('')
    emit('    set_kind("%s")', meta.kind or "binary")
    emit('    set_homepage("%s")', meta.homepage or "")
    emit('    set_description("%s")', meta.description or "")

    local vm_code = version_map_code(config)
    if vm_code then
        emit('')
        emit('%s', vm_code)
    end

    emit('')
    local platform_set = {}
    for pid, _ in pairs(config.assets) do
        platform_set[pid] = true
    end
    if config.source_overrides then
        for _, override in ipairs(config.source_overrides) do
            if override.assets then
                for pid, _ in pairs(override.assets) do
                    platform_set[pid] = true
                end
            end
        end
    end
    local sorted_platforms = {}
    for pid, _ in pairs(platform_set) do
        table.insert(sorted_platforms, pid)
    end
    table.sort(sorted_platforms)

    local groups = group_platforms_by_host(sorted_platforms)

    for _, group in ipairs(groups) do
        local host = group.host
        local platforms = group.platforms
        local arch_platforms = {}
        local default_platform = nil
        for _, p in ipairs(platforms) do
            if p.arch_check then
                table.insert(arch_platforms, p)
            else
                default_platform = p
            end
        end

        local prefix = (groups[1] == group) and "    if " or "    elseif "
        if #platforms == 1 then
            local p = platforms[1]
            local condition = p.arch_check and format('is_host("%s") and (%s)', host, p.arch_check) or format('is_host("%s")', host)
            emit('%s%s then', prefix, condition)
            _emit_platform_block(emit, config, p.id, ic, "        ")
        elseif #arch_platforms > 0 then
            emit('%sis_host("%s") then', prefix, host)
            for idx, ap in ipairs(arch_platforms) do
                local kw = (idx == 1) and "if" or "elseif"
                emit('        %s %s then', kw, ap.arch_check)
                _emit_platform_block(emit, config, ap.id, ic, "            ")
            end
            if default_platform then
                emit('        else')
                _emit_platform_block(emit, config, default_platform.id, ic, "            ")
            end
            emit('        end')
        else
            emit('%sis_host("%s") then', prefix, host)
            if default_platform then
                _emit_platform_block(emit, config, default_platform.id, ic, "        ")
            end
        end
    end

    if #groups > 0 then
        emit('    end')
    end

    local template = load_template(config.install)
    local template_code = template.generate(pkg_name, config)
    if template_code and #template_code > 0 then
        emit('')
        for _, line in ipairs(template_code) do
            emit('%s', line)
        end
    end

    emit('')
    return (table.concat(lines, "\n"):gsub("%s+$", ""))
end

function _emit_platform_block(emit, config, platform_id, ic, indent)
    indent = indent or "        "
    local has_version_map = config.version_map ~= nil
    local hash_policy = ic and ic.hash_policy

    import("provider")
    local source_groups = provider.group_versions_by_source(config)

    local first_source = true
    for _, sg in ipairs(source_groups) do
        local src = sg.source
        local versions = {}
        for _, v in ipairs(sg.versions) do
            if not is_excluded(config, v, platform_id) then
                table.insert(versions, v)
            end
        end

        local url, fallback_url = build_xmake_url_for_source(src, platform_id)
        if url and #versions > 0 then
            if not first_source then
                emit('%s-- legacy source', indent)
            end
            first_source = false

            if has_version_map then
                if fallback_url then
                    emit('%sadd_urls("%s",', indent, url)
                    emit('%s         "%s", {version = function (version)', indent, fallback_url)
                else
                    emit('%sadd_urls("%s", {version = function (version)', indent, url)
                end
                emit('%s    return version_map[tostring(version)] or tostring(version)', indent)
                emit('%send})', indent)
            else
                if fallback_url then
                    emit('%sadd_urls("%s",', indent, url)
                    emit('%s         "%s")', indent, fallback_url)
                else
                    emit('%sadd_urls("%s")', indent, url)
                end
            end

            for _, version in ipairs(versions) do
                local hash = "dummy"
                if hash_policy ~= "dummy" and config.hashes and config.hashes[version] then
                    hash = config.hashes[version][platform_id] or "dummy"
                end
                emit('%sadd_versions("%s", "%s")', indent, version, hash)
            end
        end
    end
end

function generate_to_file(pkg_name, config, output_path)
    local content = generate(pkg_name, config)
    io.writefile(output_path, content .. "\n")
    return content
end
