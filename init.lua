-- GitHub for Otium: one repository for each vault, its notes kept there and its issues at hand.
--
-- Repository: Settings > Plugins > GitHub names it, or Choose… picks one of yours once you sign in.
-- Sync: GitHub Sync connects the vault to it the first time, then keeps it there; Settings > Sync does it on its
-- own. Every change is committed (as your GitHub account, unless the vault's git config names you), the
-- repository's commits come, and this vault's go. GitHub Changes lists what changed, with diffs.
--
-- Issues: GitHub Issues lists the repository's, with drafts kept until Save; GitHub Issue from Note turns a note
-- into one, and the note links to it. One sign-in, Otium's own, does all of it.

local api = require("api")

require("sync")
require("issues")

otium.command.add("GitHub Choose Repository", {
    desc = "Pick one of yours for this vault: where Sync keeps its notes, and whose issues GitHub Issues lists",
    icon = "branch",
    run = function()
        local ok, repo = pcall(api.choose)
        if not ok then return otium.notify(api.reason(repo)) end
        if repo then otium.notify("This vault's repository is " .. repo, { action = "Show Issues", command = "GitHub Issues" }) end
    end,
})
