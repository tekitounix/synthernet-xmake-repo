-- plugins/phc/modules/provider_github.lua
--
-- GitHub Releases Provider
-- リリースアセットの存在確認、公式 SHA256 digest 抽出、新バージョン検知を GitHub API 経由で行う。

local provider_mod = import("provider")

function api_get(url)
    local argv = {"-sS", "-L", "-w", "\n%{http_code}",
                  "-H", "Accept: application/vnd.github+json",
                  "-H", "User-Agent: umi-phc"}
    local token = os.getenv("GITHUB_TOKEN")
    if token and token ~= "" then
        table.insert(argv, "-H")
        table.insert(argv, "Authorization: Bearer " .. token)
    end
    table.insert(argv, url)

    local outdata = nil
    local exec_ok = true
    try {
        function()
            outdata = os.iorunv("curl", argv)
        end,
        catch {
            function(err)
                exec_ok = false
            end
        }
    }
    if not exec_ok or not outdata then
        return false, "curl execution failed", nil
    end

    local lines = {}
    for line in outdata:gmatch("[^\n]+") do
        table.insert(lines, line)
    end
    if #lines == 0 then
        return false, "empty response", nil
    end

    local http_status = tonumber(lines[#lines]) or 0
    table.remove(lines, #lines)
    local body = table.concat(lines, "\n")

    if http_status >= 200 and http_status < 400 then
        return true, body, http_status
    else
        return false, body, http_status
    end
end

function fetch_release_digests(repo, tag)
    local api_url = ("https://api.github.com/repos/%s/releases/tags/%s"):format(repo, tag)
    local ok, body = api_get(api_url)
    if not ok then return nil end
    import("core.base.json")
    local release = try { function() return json.decode(body) end }
    if not release or type(release.assets) ~= "table" then return nil end
    local digests = {}
    for _, a in ipairs(release.assets) do
        if type(a.name) == "string" and type(a.digest) == "string" then
            local hex = a.digest:match("^sha256:([0-9a-fA-F]+)$")
            if hex and #hex == 64 then
                digests[a.name] = hex:lower()
            end
        end
    end
    return digests
end

function new(pkg_name, config)
    local self = provider_mod.new_base(pkg_name, config)

    self.repo                 = config.repo
    self.tag_pattern          = config.tag_pattern
    self.tag_regex            = config.tag_regex
    self.fallback_tag_pattern = config.fallback_tag_pattern
    self.include_prerelease   = config.include_prerelease or false

    function self.describe_source()
        if self.config.source_overrides then
            for _, ov in ipairs(self.config.source_overrides) do
                if ov.discover_from and ov.repo then
                    return "github:" .. ov.repo
                end
            end
        end
        return "github:" .. (self.repo or "?")
    end

    function self.resolve_urls()
        local results = {}
        for _, version in ipairs(self.versions) do
            local src = provider_mod.resolve_source(self.config, version)
            local tag = self.expand(src.tag_pattern, version)
            local assets = src.assets or self.assets
            for platform, template in pairs(assets) do
                if not self.is_excluded(version, platform) then
                    local asset_name = self.expand(template, version)
                    local url = ("https://github.com/%s/releases/download/%s/%s"):format(
                        src.repo, tag, asset_name)
                    table.insert(results, {
                        package  = self.pkg_name,
                        version  = version,
                        platform = platform,
                        url      = url,
                    })
                end
            end
        end
        return results
    end

    function self.check_link(asset)
        local function head_status(url, range_fallback)
            local argv = {"-sS", "-o", "/dev/null", "-w", "%{http_code}", "-L", "--max-time", "20"}
            if range_fallback then
                table.insert(argv, "-r")
                table.insert(argv, "0-0")
            else
                table.insert(argv, "--head")
            end
            table.insert(argv, url)
            local outdata = try { function() return os.iorunv("curl", argv) end }
            return outdata and tonumber(outdata:match("(%d+)")) or 0
        end

        local status = head_status(asset.url, false)
        if status >= 400 or status == 0 then
            status = head_status(asset.url, true)
        end
        if status >= 200 and status < 400 then
            return {asset = asset, status = "ok", http_status = status, error = nil}
        end
        return {
            asset       = asset,
            status      = "fail",
            http_status = status > 0 and status or nil,
            error       = status > 0 and ("HTTP " .. tostring(status)) or "connection failed",
        }
    end

    function self.discover_versions()
        local known = {}
        for _, v in ipairs(self.versions) do known[v] = true end
        local latest_known = self.versions[1]

        local discover_sources = {}
        local has_discover_from = false
        if self.config.source_overrides then
            for _, override in ipairs(self.config.source_overrides) do
                if override.discover_from then
                    has_discover_from = true
                    table.insert(discover_sources, {
                        repo = override.repo or self.repo,
                        tag_pattern = override.tag_pattern or self.tag_pattern,
                        tag_regex = override.tag_regex or self.tag_regex,
                    })
                end
            end
        end
        if not has_discover_from then
            table.insert(discover_sources, {
                repo = self.repo,
                tag_pattern = self.tag_pattern,
                tag_regex = self.tag_regex,
            })
        end

        local results = {}
        local seen = {}
        for _, ds in ipairs(discover_sources) do
            local api_url = ("https://api.github.com/repos/%s/releases?per_page=50"):format(ds.repo)
            local ok, body = api_get(api_url)
            if ok then
                import("core.base.json")
                local releases = try { function() return json.decode(body) end }
                if type(releases) == "table" then
                    local lua_pattern = nil
                    if not ds.tag_regex then
                        local escaped = ds.tag_pattern:gsub("([%.%+%-%*%?%[%]%^%$%(%)%%])", "%%%1")
                        lua_pattern = "^" .. escaped:gsub("%%%%%%%%%(version%)", "(.+)") .. "$"
                    end

                    for _, release in ipairs(releases) do
                        if not release.draft and (self.include_prerelease or not release.prerelease) then
                            local tag = release.tag_name
                            local version, mapped_version = nil, nil
                            if ds.tag_regex then
                                local c1, c2 = tag:match(ds.tag_regex)
                                if c1 and c2 then
                                    version = c1
                                    mapped_version = c1 .. "_" .. c2
                                elseif c1 then
                                    version = c1
                                end
                            elseif lua_pattern then
                                version = tag:match(lua_pattern)
                            end
                            -- Reject tags that still contain extra suffixes (e.g. ATfL vs ATfE or rc)
                            if version and version:match("^%d+[%d%.]*$") and not seen[version] then
                                seen[version] = true
                                local digests = {}
                                for _, a in ipairs(release.assets or {}) do
                                    if type(a.name) == "string" and type(a.digest) == "string" then
                                        local hex = a.digest:match("^sha256:([0-9a-fA-F]+)$")
                                        if hex and #hex == 64 then
                                            digests[a.name] = hex:lower()
                                        end
                                    end
                                end
                                local current_mapped = self.version_map[version]
                                local newer_ver = (not latest_known) or (provider_mod.version_cmp(version, latest_known) > 0)
                                local is_new = ((not known[version]) and newer_ver) or
                                    (mapped_version ~= nil and current_mapped ~= nil and mapped_version > current_mapped)
                                table.insert(results, {
                                    version        = version,
                                    mapped_version = mapped_version,
                                    tag            = tag,
                                    is_new         = is_new,
                                    source         = ds.repo,
                                    digests        = digests,
                                })
                            end
                        end
                    end
                end
            end
        end
        return results
    end

    return self
end

provider_mod.register("github-release", new)
