package("gcc-arm")

    set_kind("toolchain")
    set_homepage("https://gitlab.arm.com/tooling/gnu-toolchains-for-arm")
    set_description("Arm GNU Toolchain (arm-none-eabi)")

    local version_map = {
        ["15.3.2"] = "15.3.rel2",
        ["15.3.1"] = "15.3.rel1",
        ["14.3.1"] = "14.3.rel1",
        ["14.2.1"] = "14.2.rel1",
    }

    if is_host("linux") then
        if os.arch():find("arm64") or os.arch():find("aarch64") then
            add_urls("https://gitlab.arm.com/api/v4/projects/tooling%2Fgnu-toolchains-for-arm/packages/generic/gnu-toolchain/$(version)/arm-gnu-toolchain-$(version)-aarch64-arm-none-eabi.tar.xz", {version = function (version)
                return version_map[tostring(version)] or tostring(version)
            end})
            add_versions("15.3.2", "a0dc18893171d39dec82fd8d57eeab3da836fd3df4b61978db3eccbf4a6bb948")
            add_versions("15.3.1", "06979e0c8171de58e5dc2a2b2019330a290f30930f27728af98a83e1a7369b3a")
            -- legacy source
            add_urls("https://armkeil.blob.core.windows.net/developer/Files/downloads/gnu/$(version)/binrel/arm-gnu-toolchain-$(version)-aarch64-arm-none-eabi.tar.xz", {version = function (version)
                return version_map[tostring(version)] or tostring(version)
            end})
            add_versions("14.3.1", "2d465847eb1d05f876270494f51034de9ace9abe87a4222d079f3360240184d3")
            add_versions("14.2.1", "87330bab085dd8749d4ed0ad633674b9dc48b237b61069e3b481abd364d0a684")
        else
            add_urls("https://gitlab.arm.com/api/v4/projects/tooling%2Fgnu-toolchains-for-arm/packages/generic/gnu-toolchain/$(version)/arm-gnu-toolchain-$(version)-x86_64-arm-none-eabi.tar.xz", {version = function (version)
                return version_map[tostring(version)] or tostring(version)
            end})
            add_versions("15.3.2", "463df9665c246fa13bab2102115bbf83440661b6eb70b44f3dfd4712ca30037a")
            add_versions("15.3.1", "563bebb2b97d53382b956d6ee1fe61e2cae26699901417234a37df505ef9b5fa")
            -- legacy source
            add_urls("https://armkeil.blob.core.windows.net/developer/Files/downloads/gnu/$(version)/binrel/arm-gnu-toolchain-$(version)-x86_64-arm-none-eabi.tar.xz", {version = function (version)
                return version_map[tostring(version)] or tostring(version)
            end})
            add_versions("14.3.1", "8f6903f8ceb084d9227b9ef991490413014d991874a1e34074443c2a72b14dbd")
            add_versions("14.2.1", "62a63b981fe391a9cbad7ef51b17e49aeaa3e7b0d029b36ca1e9c3b2a9b78823")
        end
    elseif is_host("windows") then
        if os.arch() == "x86" then
            add_urls("https://gitlab.arm.com/api/v4/projects/tooling%2Fgnu-toolchains-for-arm/packages/generic/gnu-toolchain/$(version)/arm-gnu-toolchain-$(version)-mingw-w64-i686-arm-none-eabi.zip", {version = function (version)
                return version_map[tostring(version)] or tostring(version)
            end})
            add_versions("15.3.2", "93bfdac2fc5f8ed86db08689ca23fc18603efda299afd61b50f346494da6bc19")
            add_versions("15.3.1", "f1941b026f7a5383cf69ad09640dd4ef3e1479d612fd77c2c24cd820cf5c279d")
            -- legacy source
            add_urls("https://armkeil.blob.core.windows.net/developer/Files/downloads/gnu/$(version)/binrel/arm-gnu-toolchain-$(version)-mingw-w64-i686-arm-none-eabi.zip", {version = function (version)
                return version_map[tostring(version)] or tostring(version)
            end})
            add_versions("14.3.1", "836ebe51fd71b6542dd7884c8fb2011192464b16c28e4b38fddc9350daba5ee8")
            add_versions("14.2.1", "6facb152ce431ba9a4517e939ea46f057380f8f1e56b62e8712b3f3b87d994e1")
        else
            add_urls("https://gitlab.arm.com/api/v4/projects/tooling%2Fgnu-toolchains-for-arm/packages/generic/gnu-toolchain/$(version)/arm-gnu-toolchain-$(version)-mingw-w64-x86_64-arm-none-eabi.zip", {version = function (version)
                return version_map[tostring(version)] or tostring(version)
            end})
            add_versions("15.3.2", "0daff4141d4f62ad1e9794ca8bd430ef730f07fd78f6d71d2ffdffc21db8cb9e")
            add_versions("15.3.1", "b85669d3408e2ae713b17b0cc59bc4ea26369a7f2bd19108fd11df7095f159e6")
            -- legacy source
            add_urls("https://armkeil.blob.core.windows.net/developer/Files/downloads/gnu/$(version)/binrel/arm-gnu-toolchain-$(version)-mingw-w64-x86_64-arm-none-eabi.zip", {version = function (version)
                return version_map[tostring(version)] or tostring(version)
            end})
            add_versions("14.3.1", "864c0c8815857d68a1bbba2e5e2782255bb922845c71c97636004a3d74f60986")
            add_versions("14.2.1", "f074615953f76036e9a51b87f6577fdb4ed8e77d3322a6f68214e92e7859888f")
        end
    elseif is_host("macosx") then
        if os.arch() ~= "arm64" then
            add_urls("https://armkeil.blob.core.windows.net/developer/Files/downloads/gnu/$(version)/binrel/arm-gnu-toolchain-$(version)-darwin-x86_64-arm-none-eabi.tar.xz", {version = function (version)
                return version_map[tostring(version)] or tostring(version)
            end})
            add_versions("14.2.1", "2d9e717dd4f7751d18936ae1365d25916534105ebcb7583039eff1092b824505")
        else
            add_urls("https://gitlab.arm.com/api/v4/projects/tooling%2Fgnu-toolchains-for-arm/packages/generic/gnu-toolchain/$(version)/arm-gnu-toolchain-$(version)-darwin-arm64-arm-none-eabi.tar.xz", {version = function (version)
                return version_map[tostring(version)] or tostring(version)
            end})
            add_versions("15.3.2", "f011e4832046155f06408dda6b252b21b139a8159c8529802227371f06656c60")
            add_versions("15.3.1", "376808a59ca209c1413236f1c6a509e33da4b29857ab28642b9927cf3048af55")
            -- legacy source
            add_urls("https://armkeil.blob.core.windows.net/developer/Files/downloads/gnu/$(version)/binrel/arm-gnu-toolchain-$(version)-darwin-arm64-arm-none-eabi.tar.xz", {version = function (version)
                return version_map[tostring(version)] or tostring(version)
            end})
            add_versions("14.3.1", "30f4d08b219190a37cded6aa796f4549504902c53cfc3c7e044a8490b6eba1f7")
            add_versions("14.2.1", "c7c78ffab9bebfce91d99d3c24da6bf4b81c01e16cf551eb2ff9f25b9e0a3818")
        end
    end

    on_load(function (package)
        if package:is_plat("macosx") and package:arch() == "x86_64" then
            if package:version():eq("15.3.2") then
                raise("gcc-arm 15.3.2 is not available for macOS x64")
            end
        end
        if package:is_plat("macosx") and package:arch() == "x86_64" then
            if package:version():eq("15.3.1") then
                raise("gcc-arm 15.3.1 is not available for macOS x64")
            end
        end
        if package:is_plat("macosx") and package:arch() == "x86_64" then
            if package:version():eq("14.3.1") then
                raise("gcc-arm 14.3.1 is not available for macOS x64")
            end
        end

        local installdir = package:installdir()
        local check_bin = is_host("windows") and "arm-none-eabi-gcc.exe" or "arm-none-eabi-gcc"
        if not os.isdir(installdir) or not os.isfile(path.join(installdir, "bin", check_bin)) then
            cprint("${green}[gcc-arm]${clear} Preparing to install %s", package:version_str())
            cprint("${green}[gcc-arm]${clear} Expected download size: ~150MB")
            cprint("${green}[gcc-arm]${clear} Expected install size: ~1GB")
            cprint("${green}[gcc-arm]${clear} Download may take several minutes depending on your connection...")
        end

        package:addenv("PATH", "bin")

        import("core.base.global")
        local toolchain_file = path.join(package:scriptdir(), "toolchains/xmake.lua")
        if os.isfile(toolchain_file) then
            local user_toolchain_dir = path.join(global.directory(), "toolchains", "gcc-arm")
            local dest_file = path.join(user_toolchain_dir, "xmake.lua")
            local need_update = true
            if os.isfile(dest_file) then
                local src_content = io.readfile(toolchain_file)
                local dst_content = io.readfile(dest_file)
                if src_content == dst_content then
                    need_update = false
                end
            end
            if need_update then
                os.mkdir(user_toolchain_dir)
                os.cp(toolchain_file, dest_file)
                print("=> Toolchain definition installed to: %s", user_toolchain_dir)
            end
        end
    end)

    on_install("linux", "windows", "macosx", function(package)
        import("core.base.option")

        cprint("${green}[gcc-arm]${clear} Installing %s...", package:version_str())
        local originfile = package:originfile()
        if not originfile or not os.isfile(originfile) then
            raise("gcc-arm: archive not found: %s", tostring(originfile))
        end
        local filesize = os.filesize(originfile)
        cprint("${green}[gcc-arm]${clear} Archive size: ${bright}%.2f MB${clear}", filesize / 1024 / 1024)

        cprint("${green}[gcc-arm]${clear} Extracting toolchain files...")
        if originfile:endswith(".zip") then
            import("utils.archive")
            local tmpdir = path.join(os.tmpdir(), "gcc-arm-extract")
            os.rm(tmpdir)
            archive.extract(originfile, tmpdir)
            local topdirs = os.dirs(path.join(tmpdir, "*"))
            if #topdirs == 1 then
                os.mv(path.join(topdirs[1], "*"), package:installdir())
            else
                os.mv(path.join(tmpdir, "*"), package:installdir())
            end
            os.rm(tmpdir)
        else
            if option.get("verbose") or option.get("diagnosis") then
                os.vrunv("tar", {"-xvf", originfile, "-C", package:installdir(), "--strip-components=1"})
            else
                os.vrunv("tar", {"-xf", originfile, "-C", package:installdir(), "--strip-components=1"})
            end
        end

        cprint("${green}[gcc-arm]${clear} Setting up toolchain binaries...")
        if not is_host("windows") then
            local bindir = path.join(package:installdir(), "bin")
            if os.isdir(bindir) then
                os.vrunv("chmod", {"-R", "+x", bindir})
            end
        end

        cprint("${green}[gcc-arm]${clear} Verifying installation...")
        local bindir = path.join(package:installdir(), "bin")
        local exe = is_host("windows") and "arm-none-eabi-gcc.exe" or "arm-none-eabi-gcc"
        local exe_path = path.join(bindir, exe)
        if not os.isfile(exe_path) then
            raise("arm-none-eabi-gcc not found after installation: %s", exe_path)
        end

        cprint("${green}[gcc-arm]${clear} Installation completed successfully!")
        cprint("${green}[gcc-arm]${clear} Toolchain installed to: ${bright}%s${clear}", package:installdir())
    end)

    on_test(function (package)
        local exe = path.join(package:installdir(), "bin", "arm-none-eabi-gcc")
        if is_host("windows") then
            exe = exe .. ".exe"
        end
        os.vrunv(exe, {"--version"})
        os.vrunv(exe, {"--target-help"})
    end)
