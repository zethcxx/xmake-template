-- Generate .vscode/compile_commands.json on every configure.
--
-- Enabled by default; disable with `xmake f --compile-commands=n`.

option("compile-commands")
    set_default(true)
    set_showmenu(true)
    set_description("Generate compile_commands.json on configure")
option_end()

local _prepare_targets_orig
local _generated

-- The compile_commands generator emits commands for every enabled target, but
-- Xmake only prepares default and `add_tests` targets. Non-default consumers
-- then fail with "module scanner did not run". Prepare every enabled target.
local function patch_generator_target_preparation(project, target_cmds)
    if _prepare_targets_orig then
        return
    end

    _prepare_targets_orig = target_cmds.prepare_targets
    target_cmds.prepare_targets = function(targets)
        if targets ~= nil then
            return _prepare_targets_orig(targets)
        end

        local all_targets = {}
        for _, target in pairs(project.targets()) do
            if target:is_enabled() and not target:is_phony() then
                table.insert(all_targets, target)
            end
        end
        if #all_targets > 0 then
            return _prepare_targets_orig(all_targets)
        end
    end
end

-- `config_targets()` walks targets in dependency order, so the last enabled
-- target is the first point where every target has run its config hooks.
local function is_last_enabled_target(project, current)
    local last
    for _, target in ipairs(table.wrap(project.ordertargets())) do
        if target:is_enabled() then
            last = target
        end
    end
    return last == current
end

rule("vscode.compile_commands")
    set_kind("target")
    after_config(function(target)
        import("core.base.task")
        import("core.project.project")

        if _generated or not is_last_enabled_target(project, target) then
            return
        end
        if not has_config("compile-commands") then
            return
        end

        -- Do not regenerate while Xmake installs packages from source.
        if os.getenv("XMAKE_IN_XREPO") then
            return
        end

        _generated = true

        local target_cmds = import("plugins.project.utils.target_cmds", {rootdir = os.programdir()})
        local outputdir = path.join(os.projectdir(), ".vscode")
        local tmpdir = path.join(outputdir, ".compile_commands.tmp")
        local tmpfile = path.join(tmpdir, "compile_commands.json")
        local dstfile = path.join(outputdir, "compile_commands.json")

        -- Generate into a scratch directory first. Configure must never leave
        -- behind a truncated database or break an otherwise valid project, so
        -- the previous .vscode/compile_commands.json is only replaced once a
        -- complete file has been produced.
        os.tryrm(tmpdir)
        os.mkdir(tmpdir)

        local errors
        local ok = try
        {
            function ()
                -- Run the project task in-process. Spawning `xmake project`
                -- from here would deadlock on the project/package locks held
                -- by the current configure; `task.run` avoids that and still
                -- gives clangd its -isystem flags and module-aware commands.
                patch_generator_target_preparation(project, target_cmds)
                task.run("project", {
                    kind = "compile_commands",
                    outputdir = tmpdir,
                    lsp = "clangd"
                })
                if not os.isfile(tmpfile) or os.filesize(tmpfile) == 0 then
                    raise("compile_commands.json was not generated")
                end
                os.mv(tmpfile, dstfile, {force = true})
                return true
            end,
            catch
            {
                function (e)
                    errors = e
                end
            },
            finally
            {
                function ()
                    os.setenv("XMAKE_IN_COMPILE_COMMANDS_PROJECT_GENERATOR", nil)
                    os.tryrm(tmpdir)
                end
            }
        }

        if not ok then
            if type(errors) == "table" then
                errors = errors.errors or tostring(errors)
            end
            wprint("failed to generate .vscode/compile_commands.json: %s",
                tostring(errors or "unknown error"))
        end
    end)
rule_end()
