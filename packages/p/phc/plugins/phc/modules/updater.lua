-- plugins/phc/modules/updater.lua
--
-- パッケージの自動更新ロジック。
-- 新バージョン検出 → 公式 digest (GitHub API / .sha256asc / .sha256) または DL から SHA256 解決 → packages.lua 更新。

local provider_mod = import("provider")

function update_package(registry, pkg_name, opts)
    opts = opts or {}
    local config = registry.package_config(pkg_name)
    local provider = provider_mod.create(pkg_name, config)

    local target_version = opts.version
    local results = {}

    if target_version then
        for _, v in ipairs(config.versions) do
            if v == target_version then
                cprint("  ${dim}%s %s already registered${clear}", pkg_name, target_version)
                if not opts.force then
                    return {status = "skipped", reason = "already registered"}
                end
            end
        end
        local mapped_hint = (config.version_map and config.version_map[target_version]) or nil
        results.versions = {{version = target_version, mapped_version = mapped_hint, is_new = true}}
    else
        cprint("  ${dim}discovering versions for %s...${clear}", pkg_name)
        local discovered = provider.discover_versions()
        local new_versions = {}
        for _, v in ipairs(discovered) do
            if v.is_new then
                table.insert(new_versions, v)
            end
        end
        if #new_versions == 0 then
            cprint("  ${green}✓${clear} %s is up to date", pkg_name)
            return {status = "up_to_date"}
        end
        results.versions = new_versions
    end

    local hash_policy = (config.install_config or {}).hash_policy
    local all_hashes = {}
    local new_vmap = {}

    for _, ver_info in ipairs(results.versions) do
        local version = ver_info.version
        local mapped_ver = ver_info.mapped_version or (config.version_map and config.version_map[version]) or version
        if ver_info.mapped_version then
            new_vmap[version] = ver_info.mapped_version
        end
        cprint("  ${yellow}↑${clear} %s %s", pkg_name, version)

        if hash_policy == "dummy" then
            cprint("    ${dim}hash_policy=dummy, skipping download${clear}")
            all_hashes[version] = {}
        else
            local src = provider_mod.resolve_source(config, version)
            local version_assets = src.assets or config.assets
            local gh_digests = ver_info.digests
            if not gh_digests and src.type == "github-release" and src.repo then
                local gh = import("provider_github")
                local tag = (src.tag_pattern or ""):gsub("%%%(version%)", version):gsub("%%%(mapped_version%)", mapped_ver)
                gh_digests = gh.fetch_release_digests(src.repo, tag)
            end

            local version_hashes = {}
            local pkeys = {}
            for pid, _ in pairs(version_assets) do table.insert(pkeys, pid) end
            table.sort(pkeys)

            for _, platform_id in ipairs(pkeys) do
                local asset_template = version_assets[platform_id]
                local excluded = false
                if config.exclusions and config.exclusions[version] then
                    for _, ep in ipairs(config.exclusions[version]) do
                        if ep == platform_id then excluded = true; break end
                    end
                end
                -- Arm GNU Toolchain >= 14.3.1 has no macOS Intel (x86_64) build
                if pkg_name == "gcc-arm" and platform_id == "macos-x86_64" and provider_mod.version_gte(version, "14.3.1") then
                    excluded = true
                end
                if excluded then
                    cprint("    ${dim}skip${clear} %s/%s (excluded)", version, platform_id)
                    goto continue_platform
                end

                local url, filename = _build_download_url(config, version, mapped_ver, platform_id, asset_template)
                if not url then
                    cprint("    ${red}✗${clear} %s/%s — cannot build URL", version, platform_id)
                    goto continue_platform
                end

                local hash = nil
                if gh_digests and filename and gh_digests[filename] then
                    hash = gh_digests[filename]
                end
                if not hash then
                    hash = _fetch_sidecar_sha256(url)
                end
                if not hash then
                    cprint("    ${dim}downloading${clear} %s/%s...", version, platform_id)
                    hash = _download_and_hash(url, pkg_name, version, platform_id)
                end

                if hash then
                    version_hashes[platform_id] = hash
                    cprint("    ${green}✓${clear} %s/%s → %s", version, platform_id, hash:sub(1, 16) .. "...")
                else
                    cprint("    ${red}✗${clear} %s/%s — hash/download failed", version, platform_id)
                    return {status = "error", reason = format("download failed: %s/%s", version, platform_id)}
                end

                ::continue_platform::
            end
            all_hashes[version] = version_hashes
        end
    end

    results.hashes = all_hashes
    results.version_map = new_vmap
    results.status = "success"
    return results
end

function apply_update(registry, pkg_name, update_result, packages_lua_path)
    if update_result.status ~= "success" then return false end

    local data = io.load(packages_lua_path)
    if not data then
        raise("cannot load packages.lua: %s", packages_lua_path)
    end

    local config = data[pkg_name]
    if not config then
        raise("package '%s' not found in packages.lua", pkg_name)
    end

    for _, ver_info in ipairs(update_result.versions) do
        local version = ver_info.version
        local exists = false
        for _, v in ipairs(config.versions) do
            if v == version then exists = true; break end
        end
        if not exists then
            table.insert(config.versions, 1, version)
        end
        if pkg_name == "gcc-arm" and provider_mod.version_gte(version, "14.3.1") then
            config.exclusions = config.exclusions or {}
            config.exclusions[version] = config.exclusions[version] or {"macos-x86_64"}
        end
    end
    table.sort(config.versions, function(a, b) return provider_mod.version_cmp(a, b) > 0 end)

    if update_result.version_map then
        for ver, mv in pairs(update_result.version_map) do
            config.version_map = config.version_map or {}
            config.version_map[ver] = mv
        end
    end

    if not config.hashes then config.hashes = {} end
    for version, platform_hashes in pairs(update_result.hashes) do
        if not config.hashes[version] then
            config.hashes[version] = {}
        end
        for pid, hash in pairs(platform_hashes) do
            config.hashes[version][pid] = hash
        end
    end

    _serialize_packages(data, packages_lua_path)
    return true
end

function _build_download_url(config, version, mapped_version, platform_id, asset_template)
    local src = provider_mod.resolve_source(config, version)
    local filename = asset_template:gsub("%%%(version%)", version):gsub("%%%(mapped_version%)", mapped_version)

    if src.type == "github-release" then
        local tag = src.tag_pattern:gsub("%%%(version%)", version):gsub("%%%(mapped_version%)", mapped_version)
        return format("https://github.com/%s/releases/download/%s/%s", src.repo, tag, filename), filename
    elseif src.type == "http-direct" then
        local base = src.base_url:gsub("%%%(mapped_version%)", mapped_version):gsub("%%%(version%)", version)
        return format("%s/%s", base, filename), filename
    end
    return nil, nil
end

function _fetch_sidecar_sha256(url)
    for _, ext in ipairs({".sha256asc", ".sha256"}) do
        local out = nil
        local ok = try {
            function()
                out = os.iorunv("curl", {"-fsSL", "--max-time", "10", url .. ext})
                return true
            end
        }
        if ok and out then
            local hex = out:match("([0-9a-fA-F]+)")
            if hex and #hex == 64 then
                return hex:lower()
            end
        end
    end
    return nil
end

function _download_and_hash(url, pkg_name, version, platform_id)
    import("net.http")
    local tmpdir = os.tmpdir()
    local filename = format("%s_%s_%s", pkg_name, version, platform_id:gsub("[^%w]", "_"))
    local tmpfile = path.join(tmpdir, filename)

    local download_ok = try { function()
        http.download(url, tmpfile)
        return true
    end }

    if not download_ok or not os.isfile(tmpfile) then
        return nil
    end

    local hash = _compute_sha256(tmpfile)
    try { function() os.rm(tmpfile) end }
    return hash
end

function _compute_sha256(filepath)
    import("lib.detect.find_tool")

    local shasum = find_tool("shasum")
    if shasum then
        local result = os.iorunv(shasum.program, {"-a", "256", filepath})
        if result then return result:split("%s+")[1] end
    end

    local sha256sum = find_tool("sha256sum")
    if sha256sum then
        local result = os.iorunv(sha256sum.program, {filepath})
        if result then return result:split("%s+")[1] end
    end

    local certutil = find_tool("certutil")
    if certutil then
        local result = os.iorunv(certutil.program, {"-hashfile", filepath, "SHA256"})
        if result then
            local lines_result = result:split("\n")
            if #lines_result >= 2 then return lines_result[2]:trim() end
        end
    end

    raise("no SHA256 tool found (shasum, sha256sum, or certutil)")
end

function _serialize_packages(data, filepath)
    local lines = {}
    local function emit(s) table.insert(lines, s) end

    emit("{")
    if data._meta then
        emit("    _meta = {")
        if data._meta.schema_version then
            emit(format("        schema_version = %d,", data._meta.schema_version))
        end
        if data._meta.description then
            emit(format('        description = "%s"', data._meta.description))
        end
        emit("    },")
    end

    local pkg_names = {}
    for k, _ in pairs(data) do
        if k ~= "_meta" then table.insert(pkg_names, k) end
    end
    table.sort(pkg_names)

    for _, name in ipairs(pkg_names) do
        local pkg = data[name]
        emit(format('    ["%s"] = {', name))
        if pkg.type then emit(format('        type = "%s",', pkg.type)) end
        if pkg.repo then emit(format('        repo = "%s",', pkg.repo)) end
        if pkg.base_url then emit(format('        base_url = "%s",', pkg.base_url)) end
        if pkg.tag_pattern then emit(format('        tag_pattern = "%s",', pkg.tag_pattern)) end
        if pkg.tag_regex then emit(format('        tag_regex = "%s",', pkg.tag_regex)) end
        if pkg.fallback_tag_pattern then emit(format('        fallback_tag_pattern = "%s",', pkg.fallback_tag_pattern)) end
        if pkg.update_check then
            emit("        update_check = {")
            if pkg.update_check.type then emit(format('            type = "%s",', pkg.update_check.type)) end
            if pkg.update_check.repo then emit(format('            repo = "%s",', pkg.update_check.repo)) end
            if pkg.update_check.url then emit(format('            url = "%s",', pkg.update_check.url)) end
            if pkg.update_check.min_version then emit(format('            min_version = "%s",', pkg.update_check.min_version)) end
            emit("        },")
        end
        if pkg.source_overrides then
            emit("        source_overrides = {")
            for _, override in ipairs(pkg.source_overrides) do
                emit("            {")
                if override.version_ge then emit(format('                version_ge = "%s",', override.version_ge)) end
                if override.repo then emit(format('                repo = "%s",', override.repo)) end
                if override.base_url then emit(format('                base_url = "%s",', override.base_url)) end
                if override.tag_pattern then emit(format('                tag_pattern = "%s",', override.tag_pattern)) end
                if override.tag_regex then emit(format('                tag_regex = "%s",', override.tag_regex)) end
                if override.fallback_tag_pattern ~= nil then
                    if override.fallback_tag_pattern == false then
                        emit("                fallback_tag_pattern = false,")
                    else
                        emit(format('                fallback_tag_pattern = "%s",', override.fallback_tag_pattern))
                    end
                end
                if override.discover_from then emit("                discover_from = true,") end
                if override.assets then
                    emit("                assets = {")
                    local okeys = {}
                    for k, _ in pairs(override.assets) do table.insert(okeys, k) end
                    table.sort(okeys)
                    for _, k in ipairs(okeys) do
                        emit(format('                    ["%s"] = "%s",', k, override.assets[k]))
                    end
                    emit("                },")
                end
                emit("            },")
            end
            emit("        },")
        end
        if pkg.versions then
            local ver_strs = {}
            for _, v in ipairs(pkg.versions) do table.insert(ver_strs, format('"%s"', v)) end
            emit(format("        versions = {%s},", table.concat(ver_strs, ", ")))
        end
        if pkg.version_map then
            emit("        version_map = {")
            local vm_keys = {}
            for k, _ in pairs(pkg.version_map) do table.insert(vm_keys, k) end
            table.sort(vm_keys, function(a, b) return provider_mod.version_cmp(a, b) > 0 end)
            for _, k in ipairs(vm_keys) do
                emit(format('            ["%s"] = "%s",', k, pkg.version_map[k]))
            end
            emit("        },")
        end
        if pkg.assets then
            emit("        assets = {")
            local asset_keys = {}
            for k, _ in pairs(pkg.assets) do table.insert(asset_keys, k) end
            table.sort(asset_keys)
            for _, k in ipairs(asset_keys) do
                emit(format('            ["%s"] = "%s",', k, pkg.assets[k]))
            end
            emit("        },")
        end
        if pkg.exclusions then
            emit("        exclusions = {")
            local ex_keys = {}
            for ver, _ in pairs(pkg.exclusions) do table.insert(ex_keys, ver) end
            table.sort(ex_keys, function(a, b) return provider_mod.version_cmp(a, b) > 0 end)
            for _, ver in ipairs(ex_keys) do
                local pstrs = {}
                for _, p in ipairs(pkg.exclusions[ver]) do table.insert(pstrs, format('"%s"', p)) end
                emit(format('            ["%s"] = {%s},', ver, table.concat(pstrs, ", ")))
            end
            emit("        },")
        end
        if pkg.metadata then
            emit("        metadata = {")
            if pkg.metadata.kind then emit(format('            kind = "%s",', pkg.metadata.kind)) end
            if pkg.metadata.homepage then emit(format('            homepage = "%s",', pkg.metadata.homepage)) end
            if pkg.metadata.description then emit(format('            description = "%s"', pkg.metadata.description)) end
            emit("        },")
        end
        if pkg.install then emit(format('        install = "%s",', pkg.install)) end
        if pkg.install_config then
            emit("        install_config = {")
            local ic = pkg.install_config
            if ic.bin_verify then
                local bv = {}
                for _, v in ipairs(ic.bin_verify) do table.insert(bv, format('"%s"', v)) end
                emit(format("            bin_verify = {%s},", table.concat(bv, ", ")))
            end
            if ic.toolchain_def then emit(format('            toolchain_def = "%s",', ic.toolchain_def)) end
            if ic.bin_check then emit(format('            bin_check = "%s",', ic.bin_check)) end
            if ic.dmg_search_pattern then
                if type(ic.dmg_search_pattern) == "table" then
                    local dsp = {}
                    for _, p in ipairs(ic.dmg_search_pattern) do table.insert(dsp, format('"%s"', p)) end
                    emit(format("            dmg_search_pattern = {%s},", table.concat(dsp, ", ")))
                else
                    emit(format('            dmg_search_pattern = "%s",', ic.dmg_search_pattern))
                end
            end
            if ic.custom_download then emit("            custom_download = true,") end
            if ic.hash_policy then emit(format('            hash_policy = "%s",', ic.hash_policy)) end
            if ic.download_size then emit(format('            download_size = "%s",', ic.download_size)) end
            if ic.install_size then emit(format('            install_size = "%s",', ic.install_size)) end
            if ic.wrapper then
                emit("            wrapper = {")
                if ic.wrapper.name then emit(format('                name = "%s",', ic.wrapper.name)) end
                if ic.wrapper.windows_name then emit(format('                windows_name = "%s"', ic.wrapper.windows_name)) end
                emit("            },")
            end
            if ic.macos_app then emit(format('            macos_app = "%s"', ic.macos_app)) end
            emit("        },")
        end
        if pkg.hashes then
            emit("        hashes = {")
            local h_versions = {}
            for v, _ in pairs(pkg.hashes) do table.insert(h_versions, v) end
            table.sort(h_versions, function(a, b) return provider_mod.version_cmp(a, b) > 0 end)
            for _, v in ipairs(h_versions) do
                local platforms = pkg.hashes[v]
                emit(format('            ["%s"] = {', v))
                local pkeys = {}
                for pk, _ in pairs(platforms) do table.insert(pkeys, pk) end
                table.sort(pkeys)
                for _, pk in ipairs(pkeys) do
                    emit(format('                ["%s"] = "%s",', pk, platforms[pk]))
                end
                emit("            },")
            end
            emit("        }")
        end
        emit("    },")
    end

    emit("}")
    emit("")
    io.writefile(filepath, table.concat(lines, "\n"))
end
