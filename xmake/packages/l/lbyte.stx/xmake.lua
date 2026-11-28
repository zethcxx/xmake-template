package("lbyte.stx")
    set_homepage("https://github.com/zethcxx/stx")
    set_description("C++23 Systems Toolbelt")

    add_urls("https://github.com/zethcxx/stx.git")
    add_versions("main", "main")
    add_versions("v0.1.0", "v0.1.0")
    add_versions("v0.2.0", "v0.2.0")
    add_versions("v0.2.1", "v0.2.1")
    add_versions("v0.3.0", "v0.3.0")
    add_versions("v0.4.0", "v0.4.0")
    add_versions("v0.5.0", "v0.5.0")

    add_configs("use_modules",  { description = "Build C++ modules", default = false, type = "boolean" })

    on_load(function (package)
        package:add("includedirs", "include")
        if package:config("use_modules") then
            package:add("cxxmodules", "modules/stx/*.cppm")
            package:kind("library", {modulesonly = true})
        else
            package:kind("library", {headeronly =  true})
        end
    end)

    on_install( function( package )
        local configs = {}
        local includedir = package:installdir("include")

        if package:config( "use_modules" ) then
            configs.use_modules = true
        end

        import("package.tools.xmake").install( package, configs, { includedirs = includedir })
    end)

    on_test(function (package)
        assert(package:check_cxxsnippets({test = [[
            #include <lbyte/stx/core.hpp>
            using namespace lbyte;

            int main(){ return stx::u32{}; }
        ]]}, { configs = { languages = "cxx23" } }))
    end)
package_end()

