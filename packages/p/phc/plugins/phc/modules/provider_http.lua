-- plugins/phc/modules/provider_http.lua
--
-- HTTP Direct Provider
-- CDN / GitLab Package Registry の直リンク確認と、GitHub / Arm GitLab README からの新バージョン検知。

local provider_mod = import("provider")

function curl_status(...)
    local argv = {"-sS", "-o", "/dev/null", "-w", "%{http_code}", "-L"}
    for _, arg in ipairs({...}) do
        table.insert(argv, arg)
    end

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
        return 0
    end
    return tonumber(outdata:match("(%d+)")) or 0
end

function curl_text(url)
    local outdata = nil
    local ok = try {
        function()
            outdata = os.iorunv("curl", {"-fsSL", "--max-time", "15", url})
            return true
        end
    }
    if not ok then return nil end
    return outdata
end

function new(pkg_name, config)
    local self = provider_mod.new_base(pkg_name, config)

    self.base_url     = config.base_url
    self.update_check = config.update_check

    function self.describe_source()
        local uc = self.update_check
        if uc then
            if uc.repo then
                return "http-direct (via github:" .. uc.repo .. ")"
            elseif uc.url then
                return "http-direct (via " .. uc.url .. ")"
            end
        end
        return "http-direct"
    end

    function self.resolve_urls()
        local results = {}
        for _, version in ipairs(self.versions) do
            local src = provider_mod.resolve_source(self.config, version)
            local base = self.expand(src.base_url or self.base_url, version)
            local assets = src.assets or self.assets
            for platform, template in pairs(assets) do
                if not self.is_excluded(version, platform) then
                    local asset_name = self.expand(template, version)
                    local url = base .. "/" .. asset_name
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
        local status = curl_status("--head", asset.url)
        if status >= 400 or status == 0 then
            status = curl_status("-r", "0-1023", asset.url)
        end
        if status >= 200 and status < 400 then
            return {asset = asset, status = "ok", http_status = status, error = nil}
        else
            return {asset = asset, status = "fail", http_status = status,
                    error = ("HTTP %d"):format(status)}
        end
    end

    function self.discover_versions()
        if not self.update_check then return {} end

        local uc = self.update_check
        if uc.type == "github-release" then
            local gh = import("provider_github")
            local tmp = gh.new(self.pkg_name, {
                type        = "github-release",
                repo        = uc.repo,
                tag_pattern = uc.tag_pattern or "%(version)",
                tag_regex   = uc.tag_regex,
                versions    = self.versions,
                assets      = {},
                version_map = self.version_map,
            })
            return tmp.discover_versions()
        elseif uc.type == "gitlab-arm-readme" then
            local body = curl_text(uc.url)
            if not body then return {} end
            local known = {}
            for _, v in ipairs(self.versions) do known[v] = true end
            local latest_known = self.versions[1]
            local min_ver = uc.min_version or "14.0.0"
            local seen = {}
            local results = {}
            for maj, min, rel in body:gmatch("releases/(%d+)%.(%d+)%.rel(%d+)") do
                local semver = format("%s.%s.%s", maj, min, rel)
                local mapped = format("%s.%s.rel%s", maj, min, rel)
                if not seen[semver] and provider_mod.version_gte(semver, min_ver) then
                    seen[semver] = true
                    local newer_ver = (not latest_known) or (provider_mod.version_cmp(semver, latest_known) > 0)
                    table.insert(results, {
                        version        = semver,
                        mapped_version = mapped,
                        tag            = "releases/" .. mapped,
                        is_new         = (not known[semver]) and newer_ver,
                        source         = uc.url,
                    })
                end
            end
            return results
        end

        return {}
    end

    return self
end

provider_mod.register("http-direct", new)
