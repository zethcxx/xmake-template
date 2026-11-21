-- Generate ordinary translation units for single-header implementations.
--
--   add_rules("cxx.header_impls", {
--       impls = {
--           { header = "foo.h", defines = "FOO_IMPLEMENTATION" },
--           { header = "bar/baz.h",
--             defines = { "BAZ_IMPLEMENTATION", "BAZ_NO_IO" } },
--       }
--   })
--
-- Fields: header (required), defines (string/list), quote (bool), name (stem).

rule("cxx.header_impls")
    on_config(function (target)
        local function define_lines(defines)
            local lines = {}
            for _, def in ipairs(table.wrap(defines)) do
                local name, value = def:match("^%s*([^%s=]+)%s*=%s*(.-)%s*$")
                if name then
                    table.insert(lines, "#define " .. name .. " " .. value)
                else
                    table.insert(lines, "#define " .. def)
                end
            end
            return lines
        end

        local impls = target:extraconf("rules", "cxx.header_impls", "impls")
        if not impls then
            return
        end

        local outdir = path.join(target:autogendir(), "header_impls")
        os.mkdir(outdir)

        for _, impl in ipairs(table.wrap(impls)) do
            local header = assert(impl.header, "cxx.header_impls: 'header' is required")
            local stem = impl.name or (path.basename(header):gsub("[^%w_]+", "_"))
            local source = path.join(outdir, stem .. ".cpp")

            local lines = define_lines(impl.defines)
            table.insert(lines, impl.quote and ('#include "' .. header .. '"') or ("#include <" .. header .. ">"))
            io.writefile(source, table.concat(lines, "\n") .. "\n")

            target:add("files", source)
            target:fileconfig_add(source, {header_impl = true})
        end
    end)
rule_end()
