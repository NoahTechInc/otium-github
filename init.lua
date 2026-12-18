-- GitHub for Otium: one repository for each vault, its notes kept there and its issues at hand.
--
-- Repository: Settings > Plugins > GitHub names it, or Choose… picks one of yours once you sign in.
-- Sync: GitHub Sync connects the vault to it the first time, then keeps it there; Settings > Sync does it on its
-- own. Every change is committed (as your GitHub account, unless the vault's git config names you), the
-- repository's commits come, and this vault's go. GitHub Changes lists what changed, with diffs.
--
-- Issues: GitHub Issues lists the repository's, with drafts kept until Save; GitHub Issue from Note turns a note
-- into one, and the note links to it. One sign-in, Otium's own, does all of it.
--
-- Here is only what Otium needs as it starts: the views and the commands, their names, icons and panes. What
-- they do is in `sync`, `issues` and `api`, each compiled the first time it runs, so the plugin loads quickly.

local names = require("names")

local MINUTE = 60

-- `module`'s function `name`, the module compiled the first time it runs.
local function lazy(module, name)
    return function(...) return require(module)[name](...) end
end

-- A view's rows, each of `parts` drawn by `module`'s `rows`.
local function rows_of(module, parts)
    local rows = {}
    for _, part in ipairs(parts) do
        rows[part] = function(item) return require(module).rows[part](item) end
    end
    return rows
end

otium.views.add({
    name = names.CHANGES,
    icon = "branch",
    desc = "What changed since the last commit, each file's diff beside it; Commit and Sync",
    every = 30,
    items = lazy("sync", "changes"),
    rows = rows_of("sync", { "id", "text", "detail", "icon" }),
    panes = { { "rows", width = 0.3 }, "diff" },
    open = lazy("sync", "open"),
    actions = {
        { name = "Commit", icon = "check", pane = "rows", run = lazy("sync", "commit_typed") },
        { name = "Sync", icon = "sync", pane = "rows", run = lazy("sync", "now") },
        { name = "Open Note", icon = "note", pane = "diff", run = lazy("sync", "open_note") },
    },
})

-- Changes the status bar and the view follow: a note saved, made, renamed or trashed, the vault opened.
for _, event in ipairs({ "note_saved", "note_created", "note_renamed", "note_trashed" }) do
    otium.on(event, function() otium.views.refresh(names.CHANGES) end)
end
otium.on("vault_opened", lazy("sync", "vault_opened"))
otium.every(MINUTE, lazy("sync", "tick"))

otium.command.add("GitHub Sync", {
    desc = "Commit every change, bring GitHub's commits, then send this vault's",
    icon = "sync",
    run = lazy("sync", "now"),
})

otium.command.add("GitHub Commit", {
    desc = "Commit every change, with a message typed or one made for it",
    icon = "check",
    run = lazy("sync", "commit_typed"),
})

otium.command.add(
    "GitHub Pull",
    { desc = "Bring GitHub's commits, without sending this vault's", icon = "download", run = lazy("sync", "pull") }
)

otium.command.add("GitHub Push", {
    desc = "Send this vault's commits, without committing or bringing GitHub's",
    icon = "upload",
    run = lazy("sync", "push"),
})

otium.command.add(
    "GitHub History",
    { desc = "The branch's commits, newest first, each with its message", icon = "clock", run = lazy("sync", "history") }
)

otium.command.add(
    "GitHub Branches",
    { desc = "Switch to a branch, or make one", icon = "branch", run = lazy("sync", "branches") }
)

otium.views.add({
    name = names.ISSUES,
    icon = "inbox",
    desc = "The repository's issues, one opened beside them with its thread and a reply",
    every = 300,
    items = lazy("issues", "list"),
    rows = rows_of("issues", { "id", "text", "detail", "icon", "section" }),
    -- The list, the issue beside it, and its thread above the reply.
    panes = { { "rows", width = 0.25 }, "issue", { "comments", { "reply", height = 0.25 } } },
    open = lazy("issues", "open"),
    write = lazy("issues", "write"),
    actions = {
        { name = "Save", icon = "upload", pane = "issue", run = lazy("issues", "save") },
        { name = "Close Issue", icon = "check", pane = "issue", run = lazy("issues", "close") },
        { name = "Reopen", icon = "inbox", pane = "issue", run = lazy("issues", "reopen") },
        -- On the list: a new issue needs no row, and the list is read again with no key to know.
        { name = "New Issue", icon = "pencil", pane = "rows", run = lazy("issues", "new_issue") },
        { name = "Refresh", icon = "sync", pane = "rows", run = function() otium.views.refresh(names.ISSUES) end },
        { name = "Refresh", icon = "sync", pane = "comments", run = lazy("issues", "refresh_thread") },
        { name = "Post Comment", icon = "send", pane = "reply", run = lazy("issues", "post_comment") },
        { name = "Quote", icon = "quote", pane = "reply", run = lazy("issues", "quote_comment") },
        { name = "Assign to Me", icon = "person", run = lazy("issues", "assign_to_me") },
        { name = "Open on GitHub", icon = "globe", run = lazy("issues", "open_on_github") },
        { name = "Copy Link", icon = "link", run = lazy("issues", "copy_link") },
        { name = "Discard Draft", icon = "trash", run = lazy("issues", "discard_draft") },
    },
})

otium.command.add("GitHub Issue from Note", {
    desc = "A new issue's draft of this note, or of its selection, to check before Save; the note links to the issue then. "
        .. "At :, a repository after the name, as owner/name, takes it there",
    icon = "pencil",
    run = lazy("issues", "from_note"),
})

otium.command.add(
    "GitHub Open Repository",
    { desc = "The repository on GitHub, in your browser", icon = "globe", run = lazy("issues", "open_repository") }
)

otium.command.add("GitHub Choose Repository", {
    desc = "Pick one of yours for this vault: where Sync keeps its notes, and whose issues GitHub Issues lists",
    icon = "branch",
    run = lazy("api", "choose_repository"),
})
