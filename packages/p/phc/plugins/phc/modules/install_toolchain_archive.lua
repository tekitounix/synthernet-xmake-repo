-- plugins/phc/modules/install_toolchain_archive.lua
--
-- toolchain-archive インストールテンプレート。
-- clang-arm, gcc-arm, riscv32-esp 等のツールチェインパッケージ用。

function generate(pkg_name, config)
    import("provider")
    local lines = {}
    local ic = config.install_config or {}
    local label = pkg_name

    local function L(s) table.insert(lines, s) end

    local has_dmg = false
    for pid, asset in pairs(config.assets) do
        if pid:find("^macos") and asset:find("%.dmg$") then has_dmg = true; break end
    end
    if not has_dmg and config.source_overrides then
        for _, ov in ipairs(config.source_overrides) do
            for pid, asset in pairs(ov.assets or {}) do
                if pid:find("^macos") and asset:find("%.dmg$") then has_dmg = true; break end
            end
        end
    end

    local ei = has_dmg and "            " or "        "

    L('    on_load(function (package)')

    if config.exclusions then
        local ex_vers = {}
        for ver, _ in pairs(config.exclusions) do table.insert(ex_vers, ver) end
        table.sort(ex_vers, function(a, b) return provider.version_cmp(a, b) > 0 end)
        for _, ver in ipairs(ex_vers) do
            local platforms = config.exclusions[ver]
            for _, pid in ipairs(platforms) do
                if pid == "macos-x86_64" then
                    L('        if package:is_plat("macosx") and package:arch() == "x86_64" then')
                    L(format('            if package:version():eq("%s") then', ver))
                    L(format('                raise("%s %s is not available for macOS x64")', pkg_name, ver))
                    L('            end')
                    L('        end')
                end
            end
        end
        L('')
    end

    local bin_check = ic.bin_check or "gcc"
    L('        local installdir = package:installdir()')
    L(format('        local check_bin = is_host("windows") and "%s.exe" or "%s"', bin_check, bin_check))
    L('        if not os.isdir(installdir) or not os.isfile(path.join(installdir, "bin", check_bin)) then')
    L(format('            cprint("${green}[%s]${clear} Preparing to install %%s", package:version_str())', label))
    if ic.download_size then
        L(format('            cprint("${green}[%s]${clear} Expected download size: %s")', label, ic.download_size))
    end
    if ic.install_size then
        L(format('            cprint("${green}[%s]${clear} Expected install size: %s")', label, ic.install_size))
    end
    L(format('            cprint("${green}[%s]${clear} Download may take several minutes depending on your connection...")', label))
    L('        end')
    L('')
    L('        package:addenv("PATH", "bin")')

    if ic.toolchain_def then
        L('')
        L('        import("core.base.global")')
        L(format('        local toolchain_file = path.join(package:scriptdir(), "%s")', ic.toolchain_def))
        L('        if os.isfile(toolchain_file) then')
        L(format('            local user_toolchain_dir = path.join(global.directory(), "toolchains", "%s")', pkg_name))
        L('            local dest_file = path.join(user_toolchain_dir, "xmake.lua")')
        L('            local need_update = true')
        L('            if os.isfile(dest_file) then')
        L('                local src_content = io.readfile(toolchain_file)')
        L('                local dst_content = io.readfile(dest_file)')
        L('                if src_content == dst_content then')
        L('                    need_update = false')
        L('                end')
        L('            end')
        L('            if need_update then')
        L('                os.mkdir(user_toolchain_dir)')
        L('                os.cp(toolchain_file, dest_file)')
        L('                print("=> Toolchain definition installed to: %s", user_toolchain_dir)')
        L('            end')
        L('        end')
    end

    L('    end)')

    L('')
    L('    on_install("linux", "windows", "macosx", function(package)')
    L('        import("core.base.option")')
    L('')
    L(format('        cprint("${green}[%s]${clear} Installing %%s...", package:version_str())', label))

    if has_dmg then
        local dmg_pattern = ic.dmg_search_pattern
        L('')
        L('        if package:is_plat("macosx") then')
        L('            local originfile = package:originfile()')
        L('            if os.isfile(originfile) then')
        L('                local filesize = os.filesize(originfile)')
        L(format('                cprint("${green}[%s]${clear} DMG size: ${bright}%%.2f MB${clear}", filesize / 1024 / 1024)', label))
        L('            end')
        L('')
        L(format('            cprint("${green}[%s]${clear} Mounting DMG image...")', label))
        L('            local mountdir')
        L('            local result = os.iorunv("hdiutil", {"attach", package:originfile()})')
        L('            if result then')
        L('                for _, line in ipairs(result:split("\\n", {plain = true})) do')
        L('                    local pos = line:find("/Volumes", 1, true)')
        L('                    if pos then')
        L('                        mountdir = line:sub(pos):trim()')
        L('                        break')
        L('                    end')
        L('                end')
        L('            end')
        L('')
        L('            local function safe_detach()')
        L('                if mountdir and os.isdir(mountdir) then')
        L(format('                    cprint("${green}[%s]${clear} Unmounting DMG...")', label))
        L('                    try { function() os.execv("hdiutil", {"detach", mountdir, "-force"}) end }')
        L('                end')
        L('            end')
        L('')
        L('            if not mountdir or not os.isdir(mountdir) then')
        L('                raise("cannot mount DMG: %s", package:originfile())')
        L('            end')
        L(format('            cprint("${green}[%s]${clear} Mounted at: %%s", mountdir)', label))

        if dmg_pattern then
            local patterns = type(dmg_pattern) == "table" and dmg_pattern or {dmg_pattern}
            L('')
            L(format('            cprint("${green}[%s]${clear} Looking for toolchain directory...")', label))
            L('            local toolchaindir')
            L('            for _, dir in ipairs(os.dirs(path.join(mountdir, "*"))) do')
            L('                local basename = path.basename(dir)')
            local conditions = {}
            for _, pat in ipairs(patterns) do
                table.insert(conditions, format('basename:find("%s")', pat))
            end
            L(format('                if %s then', table.concat(conditions, " or ")))
            L('                    toolchaindir = dir')
            L('                    break')
            L('                end')
            L('            end')
            L('            if not toolchaindir then')
            L('                safe_detach()')
            L('                raise("toolchain directory not found in DMG: %s", mountdir)')
            L('            end')
            L(format('            cprint("${green}[%s]${clear} Found: %%s", path.basename(toolchaindir))', label))
            L('')
            L(format('            cprint("${green}[%s]${clear} Copying toolchain files...")', label))
            L('            local copy_ok = try { function()')
            L('                local rsync_path = try { function() return os.iorun("which rsync") end }')
            L('                if rsync_path and rsync_path:trim() ~= "" then')
            L('                    os.vrunv("rsync", {"-ah", "--progress", toolchaindir .. "/", package:installdir() .. "/"})')
            L('                else')
            L('                    os.vexecv("bash", {"-c", format("cp -R %s/* %s", toolchaindir, package:installdir())})')
            L('                end')
            L('                return true')
            L('            end }')
        else
            L('')
            L(format('            cprint("${green}[%s]${clear} Copying files...")', label))
            L('            local copy_ok = try { function()')
            L('                os.cp(path.join(mountdir, "*"), package:installdir())')
            L('                return true')
            L('            end }')
        end

        L('')
        L('            safe_detach()')
        L('')
        L('            if not copy_ok then')
        L('                raise("Failed to copy files from DMG")')
        L('            end')
        L('        else')
    end

    L(ei .. 'local originfile = package:originfile()')
    L(ei .. 'if not originfile or not os.isfile(originfile) then')
    L(ei .. format('    raise("%s: archive not found: %%s", tostring(originfile))', pkg_name))
    L(ei .. 'end')
    L(ei .. 'local filesize = os.filesize(originfile)')
    L(ei .. format('cprint("${green}[%s]${clear} Archive size: ${bright}%%.2f MB${clear}", filesize / 1024 / 1024)', label))
    L('')
    L(ei .. format('cprint("${green}[%s]${clear} Extracting toolchain files...")', label))
    L(ei .. 'if originfile:endswith(".zip") then')
    L(ei .. '    import("utils.archive")')
    L(ei .. format('    local tmpdir = path.join(os.tmpdir(), "%s-extract")', pkg_name))
    L(ei .. '    os.rm(tmpdir)')
    L(ei .. '    archive.extract(originfile, tmpdir)')
    L(ei .. '    local topdirs = os.dirs(path.join(tmpdir, "*"))')
    L(ei .. '    if #topdirs == 1 then')
    L(ei .. '        os.mv(path.join(topdirs[1], "*"), package:installdir())')
    L(ei .. '    else')
    L(ei .. '        os.mv(path.join(tmpdir, "*"), package:installdir())')
    L(ei .. '    end')
    L(ei .. '    os.rm(tmpdir)')
    L(ei .. 'else')
    L(ei .. '    if option.get("verbose") or option.get("diagnosis") then')
    L(ei .. '        os.vrunv("tar", {"-xvf", originfile, "-C", package:installdir(), "--strip-components=1"})')
    L(ei .. '    else')
    L(ei .. '        os.vrunv("tar", {"-xf", originfile, "-C", package:installdir(), "--strip-components=1"})')
    L(ei .. '    end')
    L(ei .. 'end')

    if has_dmg then
        L('        end')
    end

    L('')
    L(format('        cprint("${green}[%s]${clear} Setting up toolchain binaries...")', label))
    L('        if not is_host("windows") then')
    L('            local bindir = path.join(package:installdir(), "bin")')
    L('            if os.isdir(bindir) then')
    L('                os.vrunv("chmod", {"-R", "+x", bindir})')
    L('            end')
    L('        end')

    if ic.bin_verify and #ic.bin_verify > 0 then
        L('')
        L(format('        cprint("${green}[%s]${clear} Verifying installation...")', label))
        L('        local bindir = path.join(package:installdir(), "bin")')
        local verify_bin = ic.bin_check or "gcc"
        L(format('        local exe = is_host("windows") and "%s.exe" or "%s"', verify_bin, verify_bin))
        L('        local exe_path = path.join(bindir, exe)')
        L('        if not os.isfile(exe_path) then')
        L(format('            raise("%s not found after installation: %%s", exe_path)', verify_bin))
        L('        end')
    end

    L('')
    L(format('        cprint("${green}[%s]${clear} Installation completed successfully!")', label))
    L(format('        cprint("${green}[%s]${clear} Toolchain installed to: ${bright}%%s${clear}", package:installdir())', label))
    L('    end)')

    if ic.bin_verify and #ic.bin_verify > 0 then
        L('')
        L('    on_test(function (package)')
        local verify_bin = ic.bin_check or "gcc"
        L(format('        local exe = path.join(package:installdir(), "bin", "%s")', verify_bin))
        L('        if is_host("windows") then')
        L('            exe = exe .. ".exe"')
        L('        end')
        for _, cmd in ipairs(ic.bin_verify) do
            local parts = cmd:split("%s+")
            local args = {}
            for i = 2, #parts do
                table.insert(args, parts[i])
            end
            if #args > 0 then
                local args_str = table.concat(args, '", "')
                L(format('        os.vrunv(exe, {"%s"})', args_str))
            else
                L('        os.vrunv(exe, {"--version"})')
            end
        end
        L('    end)')
    end

    return lines
end
