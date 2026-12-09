-- plugins/phc/xmake.lua
--
-- Package Health Check (PHC) — CLI エントリポイント
--
-- Usage:
--   xmake phc check-links                      # 全パッケージのリンク確認
--   xmake phc check-updates                    # 上流の新バージョン検知
--   xmake phc validate                         # registry ↔ xmake.lua 整合性検証
--   xmake phc generate                         # packages.lua → xmake.lua 生成
--   xmake phc -p clang-arm update-package      # 上流の新バージョン自動追加 + xmake.lua 再生成
--   xmake phc upgrade-local                    # ローカル ~/.xmake/packages のツールチェインを最新版へ更新

task("phc")
    set_category("plugin")

    on_run(function ()
        import("core.base.option")
        import("core.base.global")
        import("modules.registry")
        import("modules.checker")
        import("modules.validator")
        import("modules.reporter")
        import("modules.generator")
        import("modules.updater")

        local function resolve_repo_paths()
            local reg_path = option.get("registry")
            local packages_dir = option.get("packages-dir")

            local roots = {}
            if os.curdir() then table.insert(roots, os.curdir()) end
            if os.projectdir() and os.projectdir() ~= os.curdir() then
                table.insert(roots, os.projectdir())
            end

            if not packages_dir then
                for _, root in ipairs(roots) do
                    local candidates = {
                        path.join(root, "packages"),
                        path.join(root, "external", "package-repositories", "xmake", "synthernet", "packages"),
                        path.join(root, "xmake-repo", "synthernet", "packages"),
                    }
                    for _, c in ipairs(candidates) do
                        if os.isdir(path.join(c, "c", "clang-arm")) then
                            packages_dir = c
                            break
                        end
                    end
                    if packages_dir then break end
                end
            end
            if not reg_path and packages_dir then
                local c = path.join(packages_dir, "p", "phc", "registry", "packages.lua")
                if os.isfile(c) then
                    reg_path = c
                end
            end
            if not reg_path then
                local c1 = path.join(global.directory(), "plugins", "phc", "registry", "packages.lua")
                if os.isfile(c1) then reg_path = c1 end
            end
            return reg_path, packages_dir
        end

        local command = option.get("command")
        if not command then
            cprint("${bright}Package Health Check (PHC)${clear}")
            cprint("")
            cprint("Usage: xmake phc [options] <command>")
            cprint("")
            cprint("Commands:")
            cprint("  check-links     Check download link availability")
            cprint("  check-updates   Detect new upstream versions")
            cprint("  validate        Verify registry ↔ xmake.lua consistency")
            cprint("  generate        Generate xmake.lua from packages.lua")
            cprint("  update-package  Add new upstream versions (SHA256 + xmake.lua)")
            cprint("  upgrade-local   Install latest toolchain versions into ~/.xmake")
            return
        end

        local reg_path, packages_dir = resolve_repo_paths()
        if not reg_path then
            raise("registry not found. Specify with: -r /path/to/packages.lua")
        end

        cprint("${dim}registry: %s${clear}", reg_path)
        local reg = registry.load(reg_path)
        local pkg_filter = option.get("package")
        local output = option.get("output")

        if command == "check-links" then
            cprint("${bright}[PHC]${clear} Checking download links...")
            cprint("")
            local report = checker.check_links(reg, pkg_filter)
            reporter.print_link_report(report)
            if output then reporter.save_json(output, report) end
            cprint("")
            if report.summary.fail > 0 then
                cprint("${red}FAIL${clear}: %d/%d links broken", report.summary.fail, report.summary.total)
                raise("broken links detected")
            else
                cprint("${green}OK${clear}: all %d links valid", report.summary.total)
            end

        elseif command == "check-updates" then
            cprint("${bright}[PHC]${clear} Checking upstream versions...")
            cprint("")
            local report = checker.check_updates(reg, pkg_filter)
            reporter.print_update_report(report)
            if output then reporter.save_json(output, report) end

        elseif command == "validate" then
            cprint("${bright}[PHC]${clear} Validating registry ↔ xmake.lua...")
            cprint("")
            if not packages_dir then
                raise("packages directory not found. Specify with --packages-dir")
            end
            local issues = validator.validate(reg, packages_dir)
            reporter.print_validation_report(issues)
            if output then reporter.save_json(output, {issues = issues}) end
            for _, issue in ipairs(issues) do
                if issue.severity == "error" then raise("validation failed") end
            end

        elseif command == "generate" then
            cprint("${bright}[PHC]${clear} Generating xmake.lua from registry...")
            cprint("")
            if reg.schema_version() < 2 then
                raise("generate requires schema_version >= 2")
            end
            if not packages_dir then
                raise("packages directory not found. Specify with --packages-dir")
            end
            local dry_run = option.get("dry-run")
            local pkg_names = reg.filter(pkg_filter)
            local generated, unchanged = 0, 0

            for _, pkg_name in ipairs(pkg_names) do
                local config = reg.package_config(pkg_name)
                if not config.install then
                    cprint("  ${dim}skip${clear} %s (no install template)", pkg_name)
                    goto continue_gen
                end
                local content = generator.generate(pkg_name, config)
                local first_char = pkg_name:sub(1, 1)
                local target_path = path.join(packages_dir, first_char, pkg_name, "xmake.lua")
                if dry_run then
                    if os.isfile(target_path) then
                        local existing = io.readfile(target_path)
                        if existing == content .. "\n" or existing == content then
                            cprint("  ${green}✓${clear} %s — no changes", pkg_name)
                            unchanged = unchanged + 1
                        else
                            cprint("  ${yellow}~${clear} %s — would be updated: %s", pkg_name, target_path)
                            generated = generated + 1
                        end
                    else
                        cprint("  ${yellow}+${clear} %s — would be created: %s", pkg_name, target_path)
                        generated = generated + 1
                    end
                else
                    os.mkdir(path.directory(target_path))
                    io.writefile(target_path, content .. "\n")
                    cprint("  ${green}✓${clear} %s → %s", pkg_name, target_path)
                    generated = generated + 1
                end
                ::continue_gen::
            end
            cprint("")
            if dry_run then
                cprint("${dim}dry-run:${clear} %d would change, %d unchanged", generated, unchanged)
            else
                cprint("${green}OK${clear}: %d package(s) generated", generated)
            end

        elseif command == "update-package" then
            cprint("${bright}[PHC]${clear} Updating packages...")
            cprint("")
            if reg.schema_version() < 2 then
                raise("update-package requires schema_version >= 2")
            end
            if not packages_dir then
                raise("packages directory not found. Specify with --packages-dir")
            end
            local targets = reg.filter(pkg_filter)
            local target_version = option.get("target-version")
            local force = option.get("force")
            if target_version and #targets > 1 then
                raise("--target-version requires -p <package>")
            end

            for _, pkg_name in ipairs(targets) do
                local result = updater.update_package(reg, pkg_name, {
                    version = target_version,
                    force = force,
                })
                if result.status == "success" then
                    updater.apply_update(reg, pkg_name, result, reg_path)
                    reg = registry.load(reg_path)
                    local updated_config = reg.package_config(pkg_name)
                    if updated_config.install then
                        local content = generator.generate(pkg_name, updated_config)
                        local first_char = pkg_name:sub(1, 1)
                        local target_path = path.join(packages_dir, first_char, pkg_name, "xmake.lua")
                        os.mkdir(path.directory(target_path))
                        io.writefile(target_path, content .. "\n")
                        cprint("  ${green}✓${clear} %s/xmake.lua regenerated", pkg_name)
                    end
                elseif result.status == "error" then
                    raise("update failed for %s: %s", pkg_name, result.reason or "unknown")
                end
            end

            local issues = validator.validate(reg, packages_dir)
            for _, issue in ipairs(issues) do
                if issue.severity == "error" then
                    reporter.print_validation_report(issues)
                    raise("validation failed after update")
                end
            end
            cprint("${green}OK${clear}: package update check/apply completed")

        elseif command == "upgrade-local" then
            cprint("${bright}[PHC]${clear} Upgrading local Xmake toolchains...")
            if not packages_dir then
                raise("packages directory not found. Specify with --packages-dir")
            end
            local repo_root = path.directory(packages_dir)
            local targets = reg.filter(pkg_filter)
            local req_lines = {
                'set_project("umi-toolchain-sync")',
                format('add_repositories("synthernet %s")', repo_root),
            }
            local count = 0
            for _, pkg_name in ipairs(targets) do
                local cfg = reg.package_config(pkg_name)
                local kind = cfg.metadata and cfg.metadata.kind
                if kind == "toolchain" or pkg_filter ~= nil then
                    local latest_ver = cfg.versions[1]
                    local ic = cfg.install_config or {}
                    local bin_check = ic.bin_check
                    local first_char = pkg_name:sub(1, 1)
                    local pkg_ver_dir = path.join(global.directory(), "packages", first_char, pkg_name, latest_ver)
                    local already = false
                    if os.isdir(pkg_ver_dir) and bin_check then
                        local installs = os.dirs(path.join(pkg_ver_dir, "*"))
                        for _, idir in ipairs(installs) do
                            local exe = is_host("windows") and (bin_check .. ".exe") or bin_check
                            if os.isfile(path.join(idir, "bin", exe)) then
                                already = true
                                break
                            end
                        end
                    end
                    if already and not option.get("force") then
                        cprint("  ${green}✓${clear} %s %s already installed in ~/.xmake", pkg_name, latest_ver)
                    else
                        cprint("  ${yellow}↑${clear} scheduling %s %s for installation...", pkg_name, latest_ver)
                        table.insert(req_lines, format('add_requires("%s %s", {alias = "%s"})', pkg_name, latest_ver, pkg_name))
                        count = count + 1
                    end
                    -- Always ensure ~/.xmake/toolchains/<pkg>/xmake.lua is synced
                    local tc_src = path.join(packages_dir, first_char, pkg_name, "toolchains", "xmake.lua")
                    if os.isfile(tc_src) then
                        local tc_dst_dir = path.join(global.directory(), "toolchains", pkg_name)
                        os.mkdir(tc_dst_dir)
                        os.cp(tc_src, path.join(tc_dst_dir, "xmake.lua"))
                    end
                end
            end
            if count > 0 and not option.get("dry-run") then
                local tmp_ws = path.join(os.tmpdir(), "umi-phc-upgrade-local")
                os.rm(tmp_ws)
                os.mkdir(tmp_ws)
                io.writefile(path.join(tmp_ws, "xmake.lua"), table.concat(req_lines, "\n") .. "\n")
                os.vrunv("xmake", {"require", "-y"}, {curdir = tmp_ws})
                os.rm(tmp_ws)
                cprint("${green}OK${clear}: %d toolchain(s) upgraded in ~/.xmake", count)
            elseif count > 0 then
                cprint("${dim}dry-run:${clear} %d toolchain(s) would be upgraded", count)
            else
                cprint("${green}OK${clear}: all local toolchains are at latest registered versions")
            end

        else
            raise("unknown subcommand: %s", command)
        end
    end)

    set_menu {
        usage = "xmake phc [options] <command>",
        description = "Package Health Check — monitor, update, and install latest toolchains",
        options = {
            {'p', "package",        "kv", nil, "Operate on specific package only"},
            {'o', "output",         "kv", nil, "Write JSON report to file"},
            {'r', "registry",       "kv", nil, "Path to packages.lua"},
            {nil, "packages-dir",   "kv", nil, "Path to packages/ directory"},
            {'n', "dry-run",        "k",  nil, "Show planned changes without writing/installing"},
            {nil, "target-version", "kv", nil, "Target version (for update-package)"},
            {nil, "force",          "k",  nil, "Force re-download / re-install"},
            {nil, "command",        "v",  nil, "Subcommand: check-links, check-updates, validate, generate, update-package, upgrade-local"},
        }
    }
task_end()
