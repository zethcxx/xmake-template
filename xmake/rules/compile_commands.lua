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

        -- Run the project task in-process. Spawning `xmake project` from here
        -- would deadlock on the project/package locks held by the current
        -- build; `task.run` avoids that and still gives clangd its -isystem
        -- flags and module-aware command lines.
        import("core.base.task")
        task.run("project", {
            kind = "compile_commands",
            outputdir = ".vscode",
            lsp = "clangd"
        })
    end)
rule_end()
