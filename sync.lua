-- The vault's notes kept on GitHub with Otium's own git, on every build: Sync commits every change, brings
-- GitHub's commits and sends this vault's. GitHub Changes lists what changed since the last commit, each file's
-- diff beside it; the status bar names the branch and how many files changed.

local api = require("api")

local sync = {}

sync.VIEW = "GitHub Changes"
local ITEM = "git"
local ORIGIN = "origin"
local HTTPS = "^https://github%.com/"
-- A repository's address to sync with: this, its owner/name, then this.
local GITHUB = "https://github.com/"
local GIT = ".git"
-- What git says when the repository's config names no one to commit as.
local NO_IDENTITY = "who commits"
-- Git's refusals as a person reads them: both sides have new commits; GitHub changed a file changed here too.
local REFUSALS = {
    { said = "both changed", plainly = "GitHub and this vault both have commits the other lacks, and Otium cannot merge them yet" },
    { said = "conflict", plainly = "GitHub changed a note this vault changed too: commit or undo yours there, then sync again" },
}
local SHORT_ID = 7
local DATE = "%Y-%m-%d %H:%M"
local MINUTE = 60
-- How many notes a commit's message names before "and N more".
local NAMED = 3
local MARKDOWN = "%.md$"
-- The Sync setting: minutes between syncs; Off and When the vault opens have none.
local OFF = "Off"
local EVERY = { ["Every 5 minutes"] = 5, ["Every 15 minutes"] = 15, ["Every hour"] = 60 }
local ICONS = {
    new = "sparkle",
    modified = "pencil",
    deleted = "trash",
    renamed = "share",
    typechange = "layers",
    conflicted = "warning",
}
local SAID = {
    new = "New",
    modified = "Changed",
    deleted = "Deleted",
    renamed = "Renamed",
    typechange = "Changed kind",
    conflicted = "In conflict",
}

-- Rows that guide, in the place of changes, when there are none to list.
local CHOOSE = {
    guide = "sync",
    title = "Choose a repository",
    detail = "Where Sync keeps this vault's notes, and whose issues GitHub Issues lists · Enter picks one",
    icon = "cloud",
}
local CONNECT = "Enter connects the vault to it and syncs"
local NOTHING = { guide = "sync", title = "Nothing changed since the last commit", icon = "check" }
local FAILED = { guide = "sync", title = "Sync failed", icon = "warning" }

-- When the last sync was tried and when one last worked, in seconds since 1970; why the last one failed, nil when
-- it did not.
local tried_at
local synced_at
local failed

local function short(id) return id:sub(1, SHORT_ID) end

local function fenced(patch) return "```diff\n" .. patch .. "```\n" end

-- A file's name as a note's title: its folder and `.md` left out.
local function title(path) return (path:match("[^/]+$"):gsub(MARKDOWN, "")) end

-- `names`, the first few, then how many more.
local function listed(names)
    local shown = {}
    for index = 1, math.min(#names, NAMED) do shown[index] = names[index] end
    local more = #names - #shown
    local text = table.concat(shown, ", ")
    return more > 0 and text .. " and " .. more .. " more" or text
end

-- A commit's message for `files`: what was done to which notes, as "Update Ideas, Todo and 2 more".
local function message_for(files)
    local names, kinds = {}, {}
    for _, file in ipairs(files) do
        names[#names + 1] = title(file.path)
        kinds[file.status] = true
    end
    local count = 0
    for _ in pairs(kinds) do count = count + 1 end
    local only = count == 1 and next(kinds)
    local verb = only == "new" and "Add" or only == "deleted" and "Delete" or "Update"
    return verb .. " " .. listed(names)
end

-- Why git refused, in plain words when it is one of the refusals a person meets.
local function refusal(problem)
    local reason = api.reason(problem)
    for _, known in ipairs(REFUSALS) do
        if reason:find(known.said, 1, true) then return known.plainly end
    end
    return reason
end

-- Every change committed with `message`: as the repository's config names you, else as your GitHub account.
-- The new commit's id; nil when nothing changed.
local function commit(message)
    local ok, id = pcall(otium.git.commit, message)
    if ok then return id end
    if not tostring(id):find(NO_IDENTITY, 1, true) then error(api.reason(id), 0) end
    local author = api.author()
    if not author then
        error("Sign in to GitHub to commit as your account, or set user.name and user.email in the vault's git config", 0)
    end
    return otium.git.commit(message, author)
end

-- The vault's origin when Sync can use it: its repository's on GitHub, over https. Nil and why not otherwise.
local function remote()
    local repo = api.repository()
    if not repo then return nil, "No repository yet: GitHub Sync picks one" end
    local url = api.origin()
    local synced = url and url:match(HTTPS) and api.repo_of(url)
    if synced and synced:lower() == repo:lower() then return url end
    return nil, "This vault does not sync with " .. repo .. " yet: GitHub Sync connects it"
end

-- The vault made a repository whose origin is its repository on GitHub, over https, one chosen first when there
-- is none; asked first when the vault has another origin, or a repository's files would come in. True when done.
local function connect()
    local repo, made = api.repository()
    if not repo then repo, made = api.choose() end
    if not repo then return false end
    local url = api.origin()
    local was = api.repo_of(url)
    local question
    if was and was:lower() == repo:lower() then
        question = "Sync over https? origin becomes " .. GITHUB .. repo .. GIT .. ", the same repository"
    elseif url then
        question = "This vault syncs with " .. url .. ". Sync with " .. repo .. " in its place?"
    elseif not made then
        question = "Keep this vault's notes in " .. repo .. "? What it holds comes into the vault, and your notes go to it"
    end
    if question and not otium.ui.confirm(question) then return false end
    otium.git.init()
    otium.git.remote(ORIGIN, GITHUB .. repo .. GIT)
    return true
end

-- The origin to sync with, the vault connected to its repository first when it is not yet. Nil when it is not,
-- and why when that was not your choice.
local function connected()
    local url = remote()
    if url then return url end
    local ok, done = pcall(connect)
    if not ok then return nil, api.reason(done) end
    return done and remote() or nil
end

-- The branch and how many files changed, in the status bar, a click opening GitHub Changes; nothing for no repository.
local function show_status(status)
    if not status then return otium.status.set(ITEM, nil) end
    local changed = #status.files
    local text = (status.branch or "detached") .. (changed > 0 and " · " .. changed .. " changed" or "")
    otium.status.set(ITEM, failed and text .. " · sync failed" or text, { command = sync.VIEW, icon = failed and "warning" or "branch" })
end

-- How long ago, in words a person says.
local function ago(time)
    local minutes = math.floor((os.time() - time) / MINUTE)
    if minutes < 1 then return "just now" end
    if minutes < MINUTE then return minutes .. " min ago" end
    return os.date(DATE, time)
end

-- Brings GitHub's commits, commits every change, then sends this vault's. GitHub's come first, under the changes
-- not yet committed, so two Macs that changed different notes never stand apart. `quiet`: an automatic sync,
-- which never asks to sign in and is not run without a token. What it did, in words; nil when it did not run.
function sync.run(quiet)
    local url, why = remote()
    if not url then error(why, 0) end
    local token = otium.auth.token(not quiet and { ask = true } or nil)
    if not token then
        if quiet then return nil end
        error("Not signed in to GitHub: nothing was synced", 0)
    end
    otium.status.set(ITEM, "Syncing…", { command = sync.VIEW, icon = "sync" })
    -- An empty repository has nothing to bring: the push makes its branch.
    local pulled, came = pcall(otium.git.pull, { token = token })
    local files = otium.git.status().files
    local committed = #files > 0 and commit(message_for(files)) and #files
    local pushed, refused = pcall(otium.git.push, { token = token })
    tried_at = os.time()
    otium.views.refresh(sync.VIEW)
    -- A pull refused says why the push is too: GitHub has commits this vault has not.
    if not pushed then error(refusal(pulled and refused or came), 0) end
    synced_at = tried_at
    local done = {}
    if committed then done[#done + 1] = "committed " .. committed .. (committed == 1 and " file" or " files") end
    if pulled and came > 0 then done[#done + 1] = "brought " .. came .. (came == 1 and " commit" or " commits") end
    return #done > 0 and "Synced: " .. table.concat(done, ", ") or "Synced: up to date"
end

-- An automatic sync: nothing said when it works; a notice when it starts failing, the status bar until it works again.
local function quietly()
    if not remote() then return end
    local ok, problem = pcall(sync.run, true)
    local was = failed
    failed = not ok and api.reason(problem) or nil
    if failed and failed ~= was then
        otium.notify("GitHub sync failed: " .. failed, { action = "Show", command = sync.VIEW })
    end
    otium.views.refresh(sync.VIEW)
end

-- Sync from a command or a button, the vault connected first when it is not: what it did, or why it could not.
function sync.now()
    local already = remote()
    local url, why = connected()
    if not url then
        otium.views.refresh(sync.VIEW)
        if why then otium.notify(why) end
        return
    end
    local ok, said = pcall(sync.run, false)
    failed = not ok and api.reason(said) or nil
    otium.views.refresh(sync.VIEW)
    otium.notify((already and "" or "This vault syncs with " .. api.repo_of(url) .. ". ") .. (failed or said))
end

-- Every change committed with a message typed, or the one made for it.
function sync.commit_typed()
    local ok, status = pcall(otium.git.status)
    if not ok then return otium.notify("This vault is no repository yet: GitHub Sync keeps it in yours") end
    if #status.files == 0 then return otium.notify("Nothing to commit") end
    local made = message_for(status.files)
    local typed = otium.ui.input({ prompt = "Commit message (empty: " .. made .. ")" })
    if typed == nil then return end
    local ok, id = pcall(commit, typed ~= "" and typed or made)
    otium.views.refresh(sync.VIEW)
    if not ok then return otium.notify(api.reason(id)) end
    otium.notify("Committed " .. #status.files .. (#status.files == 1 and " file" or " files") .. " as " .. short(id))
end

-- The note at `path` opened; its changes shown when it is gone.
local function open_file(path)
    for _, note in ipairs(otium.vault.notes({ folder = path:match("^(.+)/[^/]+$") })) do
        if note.path == path then return otium.vault.open(note.id) end
    end
    otium.notify(title(path) .. " is no note of this vault now")
end

-- What changed since the last commit, a guiding row when nothing did; the status bar told too.
local function changes()
    local ok, status = pcall(otium.git.status)
    show_status(ok and status or nil)
    local rows = {}
    local url = remote()
    local repo = api.repository()
    if not url then
        rows[1] = repo and { guide = "sync", title = "Sync this vault with " .. repo, detail = CONNECT, icon = "cloud" } or CHOOSE
    elseif failed then
        rows[1] = { guide = FAILED.guide, title = FAILED.title, detail = failed .. " · Enter tries again", icon = FAILED.icon }
    end
    if not ok then return rows end
    if url and #status.files == 0 then
        local detail = synced_at and "Synced " .. ago(synced_at) .. " · Enter syncs" or "Enter syncs with " .. repo
        rows[#rows + 1] = { guide = NOTHING.guide, title = NOTHING.title, detail = detail, icon = NOTHING.icon }
    end
    for _, file in ipairs(status.files) do rows[#rows + 1] = file end
    return rows
end

otium.views.add({
    name = sync.VIEW,
    icon = "branch",
    desc = "What changed since the last commit, each file's diff beside it; Commit and Sync",
    every = 30,
    items = changes,
    rows = {
        id = function(item) return item.guide or item.path end,
        text = function(item) return item.title or title(item.path) end,
        detail = function(item)
            if item.guide then return item.detail end
            local folder = item.path:match("^(.+)/[^/]+$")
            return SAID[item.status] .. (folder and " · " .. folder or "")
        end,
        icon = function(item) return item.icon or ICONS[item.status] end,
    },
    panes = { { "rows", width = 0.3 }, "diff" },
    open = function(item)
        if item.guide then return sync.now() end
        local patch = otium.git.diff({ path = item.path })
        local shown = patch ~= "" and fenced(patch) or "No text to show: the file is not text, or only its mode changed.\n"
        otium.ui.show("# " .. title(item.path) .. "\n\n" .. SAID[item.status] .. " · " .. item.path .. "\n\n" .. shown, {
            id = "diff:" .. item.path,
            pane = "diff",
            read_only = true,
        })
    end,
    actions = {
        { name = "Commit", icon = "check", pane = "rows", run = function() sync.commit_typed() end },
        { name = "Sync", icon = "sync", pane = "rows", run = function() sync.now() end },
        { name = "Open Note", icon = "note", pane = "diff", run = function(item) if item.path then open_file(item.path) end end },
    },
})

-- Changes the status bar and the view follow: a note saved, made, renamed or trashed, the vault opened.
local function changed() otium.views.refresh(sync.VIEW) end
for _, event in ipairs({ "note_saved", "note_created", "note_renamed", "note_trashed" }) do otium.on(event, changed) end

otium.on("vault_opened", function()
    changed()
    if otium.settings.get("sync") ~= OFF then quietly() end
end)

-- Each minute, a sync when the setting's time has passed since the last.
otium.every(MINUTE, function()
    local minutes = EVERY[otium.settings.get("sync")]
    if minutes and (not tried_at or os.time() - tried_at >= minutes * MINUTE) then quietly() end
end)

otium.command.add("GitHub Sync", {
    desc = "Commit every change, bring GitHub's commits, then send this vault's",
    icon = "sync",
    run = function() sync.now() end,
})

otium.command.add("GitHub Commit", {
    desc = "Commit every change, with a message typed or one made for it",
    icon = "check",
    run = function() sync.commit_typed() end,
})

otium.command.add("GitHub Pull", {
    desc = "Bring GitHub's commits, without sending this vault's",
    icon = "download",
    run = function()
        local url, why = connected()
        if not url then return why and otium.notify(why) end
        local token = otium.auth.token({ ask = true })
        if not token then return end
        local ok, came = pcall(otium.git.pull, { token = token })
        changed()
        otium.notify(not ok and refusal(came) or came == 0 and "Up to date" or "Brought " .. came .. (came == 1 and " commit" or " commits"))
    end,
})

otium.command.add("GitHub Push", {
    desc = "Send this vault's commits, without committing or bringing GitHub's",
    icon = "upload",
    run = function()
        local url, why = connected()
        if not url then return why and otium.notify(why) end
        local token = otium.auth.token({ ask = true })
        if not token then return end
        local ok, refused = pcall(otium.git.push, { token = token })
        otium.notify(ok and "Sent" or refusal(refused))
    end,
})

otium.command.add("GitHub History", {
    desc = "The branch's commits, newest first, each with its message",
    icon = "clock",
    run = function()
        local ok, commits = pcall(otium.git.log)
        if not ok or #commits == 0 then return otium.notify("No commit yet") end
        otium.ui.pick(commits, {
            title = #commits .. " commits",
            text = function(picked) return picked.summary end,
            detail = function(picked) return short(picked.id) .. " · " .. picked.author .. " · " .. ago(picked.time) end,
            preview = function(picked) return picked.message end,
        })
    end,
})

otium.command.add("GitHub Branches", {
    desc = "Switch to a branch, or make one",
    icon = "branch",
    run = function()
        local ok, branches = pcall(otium.git.branches)
        if not ok then return otium.notify("This vault is no repository yet: GitHub Sync keeps it in yours") end
        local rows = { { new = true } }
        for _, branch in ipairs(branches) do rows[#rows + 1] = branch end
        local picked = otium.ui.pick(rows, {
            title = "Branches",
            text = function(row) return row.new and "New Branch…" or row.name end,
            icon = function(row) return row.new and "sparkle" or row.current and "check" or "branch" end,
            detail = function(row) return row.current and "Checked out" or nil end,
        })
        if not picked or picked.current then return end
        local name = picked.name
        if picked.new then
            name = otium.ui.input({ prompt = "New branch, from this commit" })
            if not name or name == "" then return end
        end
        local switched, refused = pcall(otium.git.switch, name, { create = picked.new })
        changed()
        otium.notify(switched and "On " .. name or api.reason(refused))
    end,
})

return sync
