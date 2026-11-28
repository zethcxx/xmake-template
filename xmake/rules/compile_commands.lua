-- Generate compile_commands.json after building.
--
-- Enabled by default; disable with `xmake f --compile-commands=n`.

option("compile-commands")
    set_default(true)
    set_showmenu(true)
    set_description("Generate compile_commands.json after building")
option_end()

rule("vscode.compile_commands")
    set_kind("project")
    after_build(function()
        if not has_config("compile-commands") then
            return
        end

        -- Do not regenerate while Xmake installs packages from source.
        if os.getenv("XMAKE_IN_XREPO") then
            return
        end

        import("core.base.task")
        import("core.project.config")
        import("core.project.depend")
        import("core.project.project")

        local dependfile = path.join(config.builddir(), ".gens", "rules", "vscode.compile_commands.d")
        local sourcefiles = {}
        local function add_files(files)
            for _, file in ipairs(files) do
                if type(file) == "string" then
                    table.insert(sourcefiles, file)
                end
            end
        end
        for _, target in pairs(project.targets()) do
            add_files(target:sourcefiles())
            add_files(target:headerfiles())
        end
        table.sort(sourcefiles)

        -- Run the project task in-process. Spawning `xmake project` from here
        -- would deadlock on the project/package locks held by the current
        -- build; `task.run` avoids that and still gives clangd its -isystem
        -- flags and module-aware command lines.
        --
        -- Track project files and config so incremental builds keep the last
        -- complete database instead of regenerating a partial one.
        depend.on_changed(function ()
            task.run("project", {
                kind = "compile_commands",
                outputdir = ".vscode",
                lsp = "clangd"
            })
        end, {
            dependfile = dependfile,
            files = table.join(project.allfiles(), config.filepath()),
            values = sourcefiles
        })
    end)
rule_end()
