-- GitHub Issues: a repository's issues; the one opened beside them, its thread to read and a pane to reply in.
-- Public repositories read signed out; a private one, and every change, sign in first. R in the list reads it
-- again, q closes it. New Issue starts a draft, a row above the issues until Save sends it, kept across launches;
-- GitHub Issue from Note makes one of the note open, or its selection, and links the note to its issue once saved.

local api = require("api")

local VIEW = "GitHub Issues"
local PAGE = 100
local DAY_LENGTH = 10
local DIVIDER = "---"
local CLOSED = "closed"
-- What the reply pane holds before anything is written: never posted.
local REPLY_HINT = "<!-- Write your comment here, then Post Comment (or :w). Quote puts a comment above it. -->\n\n"
local NEW_ISSUE = "# Title\n\n" .. DIVIDER .. "\n\nWhat the issue is about.\n"
-- What a draft's row and its pane are known by, its number after it.
local DRAFT_ID = "draft:"
local NEW_ID = "new:"
local UNTITLED = "Untitled"
local DRAFT_DETAIL = "Draft, not on GitHub yet"
local NOT_YET = "A draft is not on GitHub yet: Save it first"
-- What the drafts are kept under (`otium.data`).
local DRAFTS = "drafts"
-- A note's frontmatter, its first heading, and its wiki links, `[[target|shown]]` and `[[target]]`, an embed's `!` too.
local FRONTMATTER = "^%-%-%-\n.-\n%-%-%-\n"
local FIRST_HEADING = "^%s*#+%s+([^\n]+)\n?(.*)$"
local NAMED_LINK = "!?%[%[[^%]|]+|([^%]]+)%]%]"
local LINK = "!?%[%[([^%]]+)%]%]"
-- A repository as `:github-issue-from-note owner/name` names it.
local REPO_NAME = "^[%w._-]+/[%w._-]+$"
-- The frontmatter key of a note a draft was made from, which names its issue once saved.
local ISSUE_KEY = "issue"
-- The repository in an issue's API address, and git's icon beside its name in the status bar.
local REPO_IN_URL = "/repos/([^/]+/[^/]+)"
local REPO_ICON = "branch"
-- What the panes are known by while they show no issue, the repository after it.
local PICK_ONE = "pick:"

-- Rows that guide, in the place of issues, when the view cannot list any.
local CHOOSE = {
    guide = "repo",
    title = "Choose a repository",
    detail = "Enter picks one of yours, or name one in Settings > Plugins > GitHub",
    icon = "folder",
}
local SIGN_IN = {
    guide = "sign_in",
    title = "Sign in to GitHub",
    detail = "This repository is private, or GitHub shows it only to you signed in",
    icon = "person",
}

-- What this plugin keeps between its functions: the issue the panes show (its buttons act on it, and a refresh
-- keeps what the reply pane holds), each thread shown, the drafts by their numbers, how many were started,
-- and the one the issue pane shows.
local showing
local threads = {}
local drafts = {}
local drafted = 0
local creating

-- The drafts kept from before: each knows its number.
for _, draft in ipairs(otium.data.get(DRAFTS) or {}) do
    drafts[draft.number] = draft
    drafted = math.max(drafted, draft.number)
end

-- The drafts written down, so they outlast a quit: a list, in the order they were started.
local function save_drafts()
    local list = {}
    for number = 1, drafted do list[#list + 1] = drafts[number] end
    otium.data.set(DRAFTS, list)
end

-- A new draft of `repo`, written down; its number. `from` and `note`: the title and the id of the note it was made of.
local function new_draft(repo, text, from, note)
    drafted = drafted + 1
    drafts[drafted] = { number = drafted, repo = repo, text = text, from = from, note = note }
    save_drafts()
    return drafted
end

local function names(list, field)
    local listed = {}
    for _, item in ipairs(list or {}) do listed[#listed + 1] = field and item[field] or item end
    return listed
end

-- The drafts of `repo`, newest first, as rows above its issues.
local function draft_rows(repo)
    local rows = {}
    for number = drafted, 1, -1 do
        local draft = drafts[number]
        if draft and draft.repo == repo then
            local title = draft.text:match("^#%s*([^\n]+)") or UNTITLED
            local detail = draft.from and DRAFT_DETAIL .. " · from " .. draft.from or DRAFT_DETAIL
            rows[#rows + 1] = { draft = number, title = title, detail = detail, icon = "pencil" }
        end
    end
    return rows
end

-- Markdown in the view's pane `pane`, known by `id`, the status bar naming the repository it is of.
local function show(text, pane, id, repo, read_only)
    otium.ui.show(text, { id = id, pane = pane, title = repo, icon = REPO_ICON, read_only = read_only })
end

-- The repository of an issue's or a thread's API address.
local function repo_of(url) return url:match(REPO_IN_URL) end

-- Whether two names are one repository's, as GitHub reads them: case aside.
local function same(one, other) return one ~= nil and other ~= nil and one:lower() == other:lower() end

-- Opens an issue in the panes; below, as the list opens the first.
local show_issue

-- The panes given the first issue `listed` when they show none of `repo`'s: as the view first opens, or after
-- another repository is chosen. A draft being written stays; with no issue listed, they are emptied.
local function show_first(repo, listed)
    if creating or (showing and same(repo_of(showing), repo)) then return end
    showing = nil
    for _, row in ipairs(listed) do
        -- An issue GitHub does not give now is left for Enter, the list shown all the same.
        if row.url then return pcall(show_issue, row.url) end
    end
    show("# " .. repo .. "\n\nNo issue to read here yet.\n", "issue", PICK_ONE .. repo, repo, true)
    show("", "comments", PICK_ONE .. repo, repo, true)
    show("", "reply", PICK_ONE .. repo, repo, true)
end

-- The issues the settings ask for, the repository's drafts above them; a guiding row when there are none to list.
local function issues()
    local repo = api.repository()
    if not repo then return { CHOOSE } end
    local state = otium.settings.get("state")
    local ok, answer = pcall(function()
        local mine = otium.settings.get("mine")
        -- Only your issues: GitHub is asked for whose, which needs you signed in.
        if mine and not api.me() then return nil end
        local query = "?per_page=" .. PAGE .. "&state=" .. state .. (mine and "&creator=" .. api.me() or "")
        local response, token = api.request("GET", api.ROOT .. "/repos/" .. repo .. "/issues" .. query)
        return { response = response, token = token }
    end)
    if not ok then
        return { { guide = "retry", title = "GitHub could not be reached", detail = api.reason(answer) .. " · Enter tries again", icon = "warning" } }
    end
    if not answer then return { SIGN_IN } end
    local response, token = answer.response, answer.token
    -- Signed out, GitHub answers for a private repository as if it were not there.
    if response.status == api.NOT_FOUND and not token then return { SIGN_IN } end
    if response.status >= api.FIRST_FAILURE then
        return { { guide = "retry", title = "GitHub answered " .. response.status, detail = repo .. " · Enter tries again", icon = "warning" } }
    end
    local listed = draft_rows(repo)
    for _, issue in ipairs(response.json) do
        if not issue.pull_request then listed[#listed + 1] = issue end
    end
    show_first(repo, listed)
    if #listed == 0 then
        local which = state == "all" and "No issues" or "No " .. state .. " issues"
        return { { guide = "new", title = which .. " in " .. repo, detail = "Enter starts a new one", icon = "inbox" } }
    end
    return listed
end

-- The issue as its pane shows it: its title, what it is, then its text under a divider, its mentions
-- links unless it is `editable`, as Save sends that text back. Each person a link to their profile.
local function issue_page(issue, editable)
    local state = issue.state == CLOSED and "Closed" or "Open"
    local facts = {
        "**" .. state .. "** · #" .. issue.number .. " · " .. api.person(issue.user.login) .. " opened "
            .. issue.created_at:sub(1, DAY_LENGTH) .. " · updated " .. issue.updated_at:sub(1, DAY_LENGTH),
    }
    local labels, assignees = names(issue.labels, "name"), names(issue.assignees, "login")
    if #labels > 0 then facts[#facts + 1] = "Labels: " .. table.concat(labels, ", ") end
    for index, login in ipairs(assignees) do assignees[index] = api.person(login) end
    if #assignees > 0 then facts[#facts + 1] = "Assigned: " .. table.concat(assignees, ", ") end
    facts[#facts + 1] = "[Open on GitHub](" .. issue.html_url .. ")"
    local body = api.plain(issue.body)
    if not editable then body = api.mentions(body) end
    return "# " .. issue.title .. "\n\n" .. table.concat(facts, "  \n") .. "\n\n" .. DIVIDER .. "\n\n" .. body .. "\n"
end

-- The thread, each comment under its author and day; kept to quote from.
local function show_thread(issue)
    local comments = api.read(issue.comments_url)
    threads[issue.url] = comments
    local parts = { "# Comments on #" .. issue.number }
    if #comments == 0 then parts[#parts + 1] = "No comments yet." end
    for _, comment in ipairs(comments) do
        parts[#parts + 1] = "## " .. api.person(comment.user.login) .. " · " .. comment.created_at:sub(1, DAY_LENGTH) .. "\n\n"
            .. api.mentions(api.plain(comment.body))
    end
    show(table.concat(parts, "\n\n" .. DIVIDER .. "\n\n") .. "\n", "comments", "comments:" .. issue.url, repo_of(issue.url), true)
end

-- The number of the draft the issue pane shows, as the view hands its panes over; nil for an issue.
local function draft_in(panes)
    local shown = panes and panes.issue
    return shown and tonumber(shown.id:match("^" .. NEW_ID .. "(%d+)$"))
end

-- Before the issue pane shows something else: what was typed in a draft there kept, its row named again.
local function keep_draft(panes)
    local number = draft_in(panes)
    local draft = number and drafts[number]
    if not draft or draft.text == panes.issue.text then return end
    draft.text = panes.issue.text
    save_drafts()
    otium.views.refresh(VIEW)
end

-- An action that keeps what a draft's pane holds first, as opening a row does.
local function keeping(run)
    return function(item, text, panes)
        keep_draft(panes)
        return run(item, text, panes)
    end
end

-- A draft in the issue pane, its row marked and the keys there to write on; Save sends it.
local function show_draft(number)
    creating = number
    local draft = drafts[number]
    show(draft.text, "issue", NEW_ID .. number, draft.repo)
    local from = draft.from and " Made from the note " .. draft.from .. ", which links to the issue once it is saved." or ""
    show("# New issue in " .. draft.repo .. "\n\nWrite its title and text in the pane beside, then Save. "
        .. "Until then it is a draft, listed above the issues." .. from .. "\n", "comments", "comments:new", draft.repo, true)
    otium.views.select(VIEW, DRAFT_ID .. number)
    otium.views.focus(VIEW, "issue")
end

-- A new draft of the repository the view shows, opened to write.
local function start_draft()
    local repo = api.repository_or_ask()
    if not repo then return end
    show_draft(new_draft(repo, NEW_ISSUE))
end

-- The issue a pane's button acts on: the row the pane shows, else the one shown last; never one of the repository
-- listed before another was chosen, which Otium still names as the panes' row.
local function shown_issue(item)
    if item and item.draft then error(NOT_YET, 0) end
    local url = item and item.url or showing
    if not url or not same(repo_of(url), api.repository()) then error("Open an issue first", 0) end
    return url
end

-- The issue as it is now on GitHub, its thread, and the reply pane: empty for another issue, kept for this one.
function show_issue(url)
    local issue = api.read(url)
    creating = nil
    local editable = api.me() ~= nil and (api.me() == issue.user.login or api.may_push(issue.repository_url))
    show(issue_page(issue, editable), "issue", "issue:" .. url, repo_of(url), not editable)
    otium.views.select(VIEW, issue.number)
    show_thread(issue)
    if showing ~= url then
        showing = url
        show(REPLY_HINT, "reply", "reply:" .. url, repo_of(url))
    end
    return issue
end

-- What a pane holds, the hint and the header left out: the title, and the text under the divider.
local function title_and_body(text)
    local title, rest = text:match("^#%s*([^\n]*)\n(.*)$")
    if not title or title == "" then error("The first line is the title, as # Title", 0) end
    local _, divider_end = rest:find("\n" .. DIVIDER .. "\n", 1, true)
    local body = divider_end and rest:sub(divider_end + 1) or rest
    return title, (body:gsub("^%s+", ""):gsub("%s+$", ""))
end

local function save(url, text)
    local title, body = title_and_body(text)
    api.written("PATCH", url, { title = title, body = body })
    otium.notify("Issue #" .. url:match("%d+$") .. " saved")
    otium.views.refresh(VIEW)
end

local function create(number, text)
    local draft = drafts[number] or error("This draft was discarded: nothing was sent", 0)
    local title, body = title_and_body(text)
    local issue = api.written("POST", api.ROOT .. "/repos/" .. draft.repo .. "/issues", { title = title, body = body })
    creating, drafts[number] = nil, nil
    save_drafts()
    -- The note the draft was made from links to its issue, when it is still there.
    if draft.note then pcall(otium.vault.set_frontmatter, draft.note, ISSUE_KEY, issue.html_url) end
    otium.notify("Issue #" .. issue.number .. " created", { action = "Open", url = issue.html_url })
    show_issue(issue.url)
    otium.views.refresh(VIEW)
end

-- The reply pane's text, the hint left out, posted; the thread shown again with it, the pane empty again.
local function post(url, text)
    local comment = text:gsub("<!%-%-.-%-%->", ""):gsub("^%s+", ""):gsub("%s+$", "")
    if comment == "" then return otium.notify("Write the comment in the reply pane first") end
    api.written("POST", url .. "/comments", { body = comment })
    show_thread(api.read(url))
    show(REPLY_HINT, "reply", "reply:" .. url, repo_of(url))
    otium.notify("Comment posted")
    otium.views.refresh(VIEW)
end

-- GitHub's Quote reply: a comment of the thread picked, quoted above what the reply pane holds.
local function quote(url, text)
    local thread = threads[url] or {}
    if #thread == 0 then return otium.notify("No comment to quote yet") end
    local comment = otium.ui.pick(thread, {
        title = "Quote a comment",
        text = function(picked) return "@" .. picked.user.login .. " · " .. picked.created_at:sub(1, DAY_LENGTH) end,
        detail = function(picked) return (api.plain(picked.body):match("[^\n]+")) end,
    })
    if not comment then return end
    local quoted = { "@" .. comment.user.login }
    for line in (api.plain(comment.body) .. "\n"):gmatch("([^\n]*)\n") do quoted[#quoted + 1] = "> " .. line end
    local written_so_far = text:gsub("<!%-%-.-%-%->", ""):gsub("^%s+", "")
    show(REPLY_HINT .. table.concat(quoted, "\n") .. "\n\n" .. written_so_far, "reply", "reply:" .. url, repo_of(url))
end

-- An issue's state set, as GitHub has it now rather than as it was opened; then it shown again.
local function set_state(url, state, said)
    if creating then return otium.notify("Save the new issue first") end
    local issue = api.read(url)
    if issue.state == state then return otium.notify("Issue #" .. issue.number .. " is " .. state .. " already") end
    api.written("PATCH", url, { state = state })
    otium.notify("Issue #" .. issue.number .. " " .. said)
    show_issue(url)
end

otium.views.add({
    name = VIEW,
    icon = "inbox",
    desc = "The repository's issues, one opened beside them with its thread and a reply",
    every = 300,
    items = issues,
    rows = {
        id = function(item) return item.guide or (item.draft and DRAFT_ID .. item.draft) or item.number end,
        text = function(item) return item.title end,
        detail = function(item)
            if item.guide or item.draft then return item.detail end
            local labels = table.concat(names(item.labels, "name"), ", ")
            return "#" .. item.number .. " · @" .. item.user.login .. (labels ~= "" and " · " .. labels or "")
        end,
        icon = function(item)
            if item.icon then return item.icon end
            if item.state == CLOSED then return "check" end
            return item.comments > 0 and "chat" or "inbox"
        end,
        section = function(item) return item.milestone and item.milestone.title or nil end,
    },
    -- The list, the issue beside it, and its thread above the reply.
    panes = { { "rows", width = 0.25 }, "issue", { "comments", { "reply", height = 0.25 } } },
    open = function(item, panes)
        keep_draft(panes)
        if item.guide == "repo" then return api.repository_or_ask() end
        if item.guide == "retry" then return otium.views.refresh(VIEW) end
        if item.guide == "new" then return start_draft() end
        if item.guide == "sign_in" then
            if otium.auth.token({ ask = true }) then otium.views.refresh(VIEW) end
            return
        end
        if item.draft then return show_draft(item.draft) end
        -- A row of the repository listed before, as `R` opens it again after another was chosen.
        if not same(repo_of(item.url), api.repository()) then return end
        show_issue(item.url)
    end,
    write = function(id, text)
        local kind, where = id:match("^(%a+):(.+)$")
        if kind == "issue" then save(where, text) elseif kind == "new" then create(tonumber(where), text) elseif kind == "reply" then post(where, text) end
    end,
    actions = {
        {
            name = "Save",
            icon = "upload",
            pane = "issue",
            run = function(_, text, panes)
                local number = draft_in(panes)
                if number then create(number, text) else save(shown_issue(), text) end
            end,
        },
        { name = "Close Issue", icon = "check", pane = "issue", run = keeping(function(item) set_state(shown_issue(item), CLOSED, "closed") end) },
        { name = "Reopen", icon = "inbox", pane = "issue", run = keeping(function(item) set_state(shown_issue(item), "open", "reopened") end) },
        -- On the list: a new issue needs no row, and the list is read again with no key to know.
        { name = "New Issue", icon = "pencil", pane = "rows", run = keeping(start_draft) },
        { name = "Refresh", icon = "sync", pane = "rows", run = function() otium.views.refresh(VIEW) end },
        { name = "Refresh", icon = "sync", pane = "comments", run = keeping(function(item) show_issue(shown_issue(item)) end) },
        { name = "Post Comment", icon = "send", pane = "reply", run = function(item, text) post(shown_issue(item), text) end },
        { name = "Quote", icon = "quote", pane = "reply", run = function(item, text) quote(shown_issue(item), text) end },
        {
            name = "Assign to Me",
            icon = "person",
            run = keeping(function(issue)
                if issue.draft then return otium.notify(NOT_YET) end
                -- Signed in first: whose account it is goes in the request.
                if not otium.auth.token({ ask = true }) then return end
                api.written("POST", issue.url .. "/assignees", { assignees = { api.me() } })
                otium.notify("Issue #" .. issue.number .. " assigned to you")
                show_issue(issue.url)
            end),
        },
        {
            name = "Open on GitHub",
            icon = "globe",
            run = function(issue)
                if issue.draft then return otium.notify(NOT_YET) end
                otium.open_url(issue.html_url)
            end,
        },
        {
            name = "Copy Link",
            icon = "link",
            run = function(issue)
                if issue.draft then return otium.notify(NOT_YET) end
                otium.clipboard.set(issue.html_url)
                otium.notify("Link to #" .. issue.number .. " copied")
            end,
        },
        {
            name = "Discard Draft",
            icon = "trash",
            run = keeping(function(item)
                if not item.draft then return otium.notify("Only a draft is discarded: this issue is on GitHub") end
                if not otium.ui.confirm("Discard the draft " .. item.title .. "?") then return end
                drafts[item.draft] = nil
                save_drafts()
                -- Its pane shows the issue shown before it, so Save there never sends its text.
                if creating == item.draft then
                    creating = nil
                    if showing then show_issue(showing) end
                end
                otium.notify("Draft discarded")
            end),
        },
    },
})

-- The note open here, or what is selected in it, as a draft: its first heading the title, else the note's own;
-- the rest the text, frontmatter left out and wiki links as their words, which GitHub would show as typed.
otium.command.add("GitHub Issue from Note", {
    desc = "A new issue's draft of this note, or of its selection, to check before Save; the note links to the issue then. "
        .. "At :, a repository after the name, as owner/name, takes it there",
    icon = "pencil",
    run = function(argument)
        local note = otium.editor.note()
        if not note or note.shown then return otium.notify("Open a note first: its text makes the draft") end
        if argument and not argument:match(REPO_NAME) then return otium.notify("Name the repository as owner/name") end
        local repo = argument or api.repository_or_ask()
        if not repo then return end
        local selection = otium.editor.selection()
        local text = (selection and selection.text or otium.editor.text()):gsub(FRONTMATTER, ""):gsub(NAMED_LINK, "%1"):gsub(LINK, "%1")
        local heading, rest = text:match(FIRST_HEADING)
        local body = (heading and rest or text):gsub("^%s+", ""):gsub("%s+$", "")
        local number = new_draft(repo, "# " .. (heading or note.title) .. "\n\n" .. DIVIDER .. "\n\n" .. body .. "\n", note.title, note.id)
        otium.views.open(VIEW)
        show_draft(number)
        otium.views.refresh(VIEW)
    end,
})

otium.command.add("GitHub Open Repository", {
    desc = "The repository on GitHub, in your browser",
    icon = "globe",
    run = function()
        local repo = api.repository_or_ask()
        if repo then otium.open_url("https://github.com/" .. repo) end
    end,
})
