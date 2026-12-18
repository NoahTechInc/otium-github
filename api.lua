-- GitHub's API, signed in or not, and which repository the vault works with.

local api = {}

api.ROOT = "https://api.github.com"
api.NOT_FOUND = 404
api.FIRST_FAILURE = 300
local UNAUTHORIZED = 401
local FORBIDDEN = 403
local HEADERS = { Accept = "application/vnd.github+json", ["User-Agent"] = "otium" }
local ORIGIN = "origin"
-- Where GitHub keeps a commit's author private and still names the account: `<id>+<login>@` it.
local NOREPLY = "@users.noreply.github.com"
-- A position Lua puts before an error's words: `file.lua:12: `.
local POSITION = "^[^\n]-:%d+: "
-- The setting that names this vault's repository, as owner/name.
local REPOSITORY = "repo"
-- A day as GitHub writes its times: 2026-12-18.
local DAY_LENGTH = 10
-- Where GitHub shows an account: its login after this.
local PROFILES = "https://github.com/"
-- An `@mention`, where it starts and the login: letters, digits and hyphens.
local MENTION = "()@(%w[%w%-]*)"
-- What before an `@` makes it no mention: a word (an email address), a link's `[`, a path's `/`.
local NOT_BEFORE_MENTION = "[%w%[/._%-]"
-- A code fence's line, and inline code, where an `@` is code.
local FENCE = "^%s*[`~][`~][`~]"
local CODE_SPAN = "()(`[^`]*`)()"

-- The signed-in account, asked once ({ login, id, name }); and for each repository, whether it may change its issues.
local account
local pushes = {}

-- What went wrong, as a person reads it: no file and line before it.
function api.reason(problem) return (tostring(problem):gsub(POSITION, "")) end

-- GitHub's answer, and the token sent with it: the user's when signed in. With `ask`, signed out, the user signs in first.
function api.request(method, url, json, ask)
    local token = otium.auth.token(ask and { ask = true } or nil)
    if ask and not token then error("Not signed in to GitHub: nothing was sent", 0) end
    local headers = {}
    for name, value in pairs(HEADERS) do
        headers[name] = value
    end
    if token then headers.Authorization = "Bearer " .. token end
    local response = otium.http.request({ method = method, url = url, headers = headers, json = json })
    -- A token GitHub refuses is forgotten, so the next try signs in again.
    if token and response.status == UNAUTHORIZED then
        otium.auth.sign_out()
        account, pushes = nil, {}
        error("GitHub refused the sign-in, now forgotten: try again to sign in", 0)
    end
    return response, token
end

-- GitHub's own words for a failure, when it gave any.
local function said(response)
    local json = type(response.json) == "table" and response.json or {}
    local detail = json.errors and json.errors[1] and json.errors[1].message
    return json.message and (": " .. json.message .. (detail and " (" .. detail .. ")" or "")) or ""
end

function api.read(url)
    local response = api.request("GET", url)
    if response.status >= api.FIRST_FAILURE then error("GitHub answered " .. response.status .. said(response), 0) end
    return response.json
end

-- A change, signed in first when need be.
function api.written(method, url, json)
    local response = api.request(method, url, json, true)
    if response.status == FORBIDDEN or response.status == api.NOT_FOUND then
        error("GitHub does not let your account change this (" .. response.status .. ")", 0)
    end
    if response.status >= api.FIRST_FAILURE then error("GitHub answered " .. response.status .. said(response), 0) end
    return response.json
end

-- The signed-in account; nil when signed out.
function api.account()
    if account == nil and otium.auth.token() then account = api.read(api.ROOT .. "/user") end
    return account
end

function api.me()
    local signed_in = api.account()
    return signed_in and signed_in.login
end

-- Who commits for the signed-in account: its name, and GitHub's private address for it. Nil when signed out.
function api.author()
    local signed_in = api.account()
    if not signed_in then return nil end
    return { name = signed_in.name or signed_in.login, email = signed_in.id .. "+" .. signed_in.login .. NOREPLY }
end

-- Whether the signed-in account may change any issue of the repository at `url`: asked once for each.
function api.may_push(url)
    if pushes[url] == nil then
        local permissions = api.read(url).permissions
        pushes[url] = permissions ~= nil and permissions.push == true
    end
    return pushes[url]
end

-- `owner/name` of a GitHub address, https or ssh; nil for another host.
function api.repo_of(url)
    local path = url and url:match("github%.com[:/]([^/]+/[^/]+)$")
    return path and (path:gsub("%.git$", ""):gsub("/$", ""))
end

-- The vault's origin; nil when the vault is no repository or has none.
function api.origin()
    local ok, url = pcall(otium.git.remote, ORIGIN)
    return ok and url or nil
end

-- This vault's repository, for its issues and its sync: the one set in Settings, else the one the vault syncs
-- with; nil when neither.
function api.repository()
    local set = otium.settings.get(REPOSITORY)
    if set and set ~= "" then return set end
    return api.repo_of(api.origin())
end

-- Your repositories to pick from, signed in first, a new private one at the top; the one picked, made when it is
-- new, kept as this vault's Repository. Its name, and whether it was made; nil when none was picked.
function api.choose()
    if not otium.auth.token({ ask = true }) then return nil end
    local repos = api.read(api.ROOT .. "/user/repos?per_page=100&sort=updated")
    local current = api.repository()
    local rows = { { new = true } }
    for _, repo in ipairs(repos) do
        rows[#rows + 1] = repo
    end
    local picked = otium.ui.pick(rows, {
        title = "This vault's repository",
        text = function(row) return row.new and "New private repository…" or row.full_name end,
        detail = function(row)
            if row.new then return "Made on your account, seen by you alone" end
            local shown = (row.private and "Private" or "Public") .. " · updated " .. row.updated_at:sub(1, DAY_LENGTH)
            return row.full_name == current and "Chosen · " .. shown or shown
        end,
        icon = function(row)
            if row.new then return "sparkle" end
            return row.full_name == current and "check" or row.private and "lock" or "globe"
        end,
    })
    if not picked then return nil end
    local made = picked.new == true
    if made then
        local name = otium.ui.input({ prompt = "Name of the new private repository" })
        if not name or name == "" then return nil end
        picked = api.written(
            "POST",
            api.ROOT .. "/user/repos",
            { name = name, private = true, description = "Notes, kept by Otium" }
        )
    end
    otium.settings.set(REPOSITORY, picked.full_name)
    return picked.full_name, made
end

-- GitHub Choose Repository, and the button beside the setting: one of yours picked, then said.
function api.choose_repository()
    local ok, repo = pcall(api.choose)
    if not ok then return otium.notify(api.reason(repo)) end
    if repo then
        otium.notify(
            "This vault's repository is " .. repo,
            { action = "Show Issues", command = require("names").ISSUES }
        )
    end
end

-- The repository, else one asked for: picked from yours when signed in, else typed in Settings, which open.
function api.repository_or_ask()
    local repo = api.repository()
    if repo then return repo end
    if otium.auth.token() then return (api.choose()) end
    otium.settings.open()
end

-- GitHub's text as a note's: Windows line ends gone, and a pasted screenshot, an HTML tag on GitHub,
-- as Markdown's own image, which Otium draws.
function api.plain(text)
    local markdown = (text or ""):gsub("\r\n", "\n")
    return (
        markdown:gsub("<img%s[^>]->", function(tag)
            local source = tag:match('src="([^"]+)"')
            return source and "![" .. (tag:match('alt="([^"]*)"') or "") .. "](" .. source .. ")" or tag
        end)
    )
end

-- An account as a link to its profile, `@login` its words.
function api.person(login) return "[@" .. login .. "](" .. PROFILES .. login .. ")" end

-- The `@mentions` of text with no code in it as links to the accounts.
local function linked(text)
    return (
        text:gsub(MENTION, function(at, login)
            if at > 1 and text:sub(at - 1, at - 1):match(NOT_BEFORE_MENTION) then return nil end
            return api.person(login)
        end)
    )
end

-- GitHub's text to read, each `@mention` a link to the account, code left as it is. Never for text
-- that is written back, which would send the links to GitHub.
function api.mentions(text)
    local lines, fenced = {}, false
    for line in (text .. "\n"):gmatch("([^\n]*)\n") do
        local shown = line
        if line:match(FENCE) then
            fenced = not fenced
        elseif not fenced then
            local pieces, from = {}, 1
            for start, span, stop in line:gmatch(CODE_SPAN) do
                pieces[#pieces + 1] = linked(line:sub(from, start - 1)) .. span
                from = stop
            end
            shown = table.concat(pieces) .. linked(line:sub(from))
        end
        lines[#lines + 1] = shown
    end
    return table.concat(lines, "\n")
end

return api
