-- Bundle backend for xmake/rules/bundle.lua.
--
-- fetch_missing(target) downloads or copies the entries declared with
-- set_values("bundle.entries", bundle.fetch { ... }) and materializes them
-- under each entry's dest. The template ships this module so the rule works
-- out of the box.

import("net.http")
import("utils.archive")

local function resolve(pathname)
    if path.is_absolute(pathname) then
        return path.normalize(pathname)
    end
    return path.normalize(path.join(os.projectdir(), pathname))
end

local function is_url(url)
    return url:match("^%a[%w+%.%-]*://") ~= nil
end

local function source_path(url)
    return is_url(url) and url or resolve(url)
end

local function decode_filename(name)
    return (name:gsub("%%(%x%x)", function(hex)
        return string.char(tonumber(hex, 16))
    end))
end

local function archive_name(entry)
    local url = entry.url:gsub("%?.*$", "")
    local name = path.filename(url)
    if name == "" or name == "." then
        name = path.filename(entry.check[1])
    end
    return decode_filename(name)
end

local function marker_path(entry)
    if path.is_absolute(entry.marker) then
        return path.normalize(entry.marker)
    end
    return path.join(resolve(entry.dest), entry.marker)
end

local function check_exists(entry, check)
    if os.isfile(resolve(check)) then
        return true
    end
    if not path.is_absolute(check) and os.isfile(path.join(resolve(entry.dest), check)) then
        return true
    end
    return false
end

local function missing(entry)
    if entry.check_strict then
        for _, check in ipairs(entry.check) do
            if not check_exists(entry, check) then
                return true
            end
        end
        return entry.marker ~= nil and not os.isfile(marker_path(entry))
    end

    for _, check in ipairs(entry.check) do
        if check_exists(entry, check) then
            return false
        end
    end
    return entry.marker == nil or not os.isfile(marker_path(entry))
end

local function gh_token()
    local token = try {function ()
        return os.iorunv("gh", {"auth", "token"})
    end}
    token = token and token:trim() or ""
    if token == "" then
        raise("bundle.fetch: auth = \"gh\" requires an authenticated GitHub CLI")
    end
    return token
end

local function download_options(entry)
    local opt = {}
    if entry.auth == "gh" and entry.url:lower():find("github", 1, true) then
        opt.headers = {"Authorization: token " .. gh_token()}
    end
    return opt
end

local function fetch_to(entry, output)
    os.mkdir(path.directory(output))
    os.tryrm(output)

    local source = source_path(entry.url)
    if os.isfile(source) then
        os.cp(source, output, {force = true})
    else
        http.download(entry.url, output, download_options(entry))
    end

    if not os.isfile(output) then
        raise("bundle.fetch: failed to fetch %s", entry.url)
    end

    if entry.sha256 then
        local digest = hash.sha256(output)
        if type(digest) ~= "string" or digest:lower() ~= entry.sha256:lower() then
            os.tryrm(output)
            raise("bundle.fetch: checksum mismatch for %s", entry.url)
        end
    end
end

local function write_marker(entry, dest)
    if not entry.marker then
        return
    end
    local marker = marker_path(entry)
    os.mkdir(path.directory(marker))
    io.writefile(marker, "")
end

local function infer_kind(entry)
    if entry.kind then
        return entry.kind
    end

    local url = entry.url:lower():gsub("%?.*$", "")
    if url:find("%.zip$") or url:find("%.tar") or url:find("%.tgz$") or
       url:find("%.tar%.gz$") or url:find("%.tar%.xz$") then
        return "archive"
    end
    return "file"
end

local function normalize_rel(pathname)
    local rel = path.unix(path.normalize(tostring(pathname)))
    rel = rel:gsub("^%./", "")
    rel = rel:gsub("^/+", "")
    rel = rel:gsub("/+$", "")
    return rel
end

local function strip_rel(rel, strip)
    strip = strip or 0
    if strip <= 0 then
        return rel
    end

    local parts = path.split(rel)
    if #parts <= strip then
        return nil
    end
    return table.concat(parts, "/", strip + 1)
end

local function matches(rel, pattern)
    pattern = normalize_rel(pattern)
    if rel == pattern then
        return true
    end
    if not pattern:find("[%*%?]") then
        return rel:startswith(pattern .. "/")
    end
    return rel:find("^" .. path.pattern(pattern) .. "$") ~= nil
end

local function selected(rel, only)
    if not only then
        return true
    end
    for _, pattern in ipairs(only) do
        if matches(rel, pattern) then
            return true
        end
    end
    return false
end

local function fetch_file(entry, dest)
    os.mkdir(dest)

    local name = path.filename(resolve(entry.check[1]))
    if name == "" or name == "." then
        name = archive_name(entry)
    end
    fetch_to(entry, path.join(dest, name))
    write_marker(entry, dest)
end

local function fetch_archive(entry, dest)
    os.mkdir(dest)

    local temporary = path.join(os.tmpdir(), "bundle-" .. archive_name(entry))
    local staging = os.tmpfile({ramdisk = false})
    os.tryrm(temporary)
    os.tryrm(staging)
    os.mkdir(staging)

    local fetched = false
    local failure = nil
    try {
        function ()
            fetch_to(entry, temporary)
            archive.extract(temporary, staging)

            local count = 0
            for _, file in ipairs(os.files(path.join(staging, "**")) or {}) do
                local rel = normalize_rel(path.relative(file, staging))
                local out_rel = strip_rel(rel, entry.strip)
                if out_rel and selected(out_rel, entry.only) then
                    local output = path.join(dest, out_rel)
                    os.mkdir(path.directory(output))
                    os.cp(file, output, {force = true})
                    count = count + 1
                end
            end

            if count == 0 then
                raise("bundle.fetch: no files matched for %s", entry.url)
            end
            write_marker(entry, dest)
            fetched = true
        end,
        catch {function (errors)
            failure = errors
        end}
    }

    os.tryrm(staging)
    os.tryrm(temporary)
    if not fetched then
        raise("%s", tostring(failure))
    end
end

function fetch_missing(target)
    for _, entry in ipairs(target:values("bundle.entries") or {}) do
        if missing(entry) then
            local dest = resolve(entry.dest)
            if infer_kind(entry) == "archive" then
                fetch_archive(entry, dest)
            else
                fetch_file(entry, dest)
            end
        end
    end
end
