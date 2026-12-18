# GitHub for Otium

Keep a vault's notes in a GitHub repository and work with its issues, in [Otium](https://otiumapp.dev/), a fast, native platform for your work.
Each vault has one repository: Sync keeps the notes there, and GitHub Issues lists its issues.
One sign-in does both.

## Install

In Otium, run **Install Plugin…** from ⌘K and type `NoahTechInc/otium-github`, or type `:install-plugin NoahTechInc/otium-github`.
It installs switched off: Settings > Plugins opens at it, beside the hosts it asks for, and one press switches it on.

## Set up

1. **Sign in.** In Settings > Plugins > GitHub, press **Sign In**.
   Otium shows a code to enter on GitHub's page, where you allow access to your repositories.
   Otium keeps the token; the plugin is handed it, never your password.
2. **Choose the repository.** Press **Choose…** beside Repository to pick one of yours, or **New private repository…** at the top of the list.
   You can also type it as `owner/name`.
   Left empty, it is the repository the vault already syncs with.

## Sync

- **GitHub Sync** brings the repository's commits, commits every change, then sends the vault's.
  The first time, it connects the vault to the repository; to one that was there before, it asks first, as its files come into the vault.
- **Commits** are named for the notes they change, as "Update Ideas, Todo and 2 more".
  They are made as the vault's git config names you, else as your GitHub account with its private noreply address.
- **On its own:** Settings > Sync runs it when the vault opens, or every 5 or 15 minutes, or every hour.
  It says nothing when it works, and shows a notice when it starts failing.
- **What changed:** the status bar shows the branch and how many files changed.
  A click opens **GitHub Changes**: each changed note, its diff beside it, with Commit and Sync.
- **More in ⌘K:** GitHub Commit with a message you type, Pull, Push, History and Branches.

It does not merge yet.
When the vault and the repository both have new commits, or both changed the same note, Sync stops and says so, and changes nothing.
It syncs over https; for a vault whose origin is an ssh address, it offers to switch it.

## Issues

- **GitHub Issues** lists the repository's issues and opens the first beside them, its comments above a pane to reply in.
  Settings choose open, closed or all, and whether only the ones you opened.
- **Read and answer:** edit an issue you opened, or one in a repository you can push to, and **Save** (or `:w`).
  Close Issue, Reopen, Post Comment and Quote are buttons on the panes.
  Assign to Me, Open on GitHub and Copy Link are on a row's right-click and in ⌘K.
- **New Issue** starts a draft in the pane, kept across launches until Save sends it.
- **GitHub Issue from Note** makes a draft of the open note, or of its selection, to check before Save.
  Once it is saved, the note's frontmatter gets `issue:` with its link.
  `:github-issue-from-note owner/name` sends it to another repository.
- People's names and `@mentions` link to their profiles.
- Public repositories read without signing in; a private one, and every change, need you signed in.

## What it reaches

- **`api.github.com` and `github.com`**, and nothing else; Otium shows both before you switch it on.
- **One note of yours:** the note an issue was made from, whose frontmatter gets the issue's link.
  Each such change is one step of Undo.
  Sync writes the repository's changes into the vault's files, as `git pull` does.

## Tests

`tests/` holds its cases, with GitHub's answers recorded.
**Check Plugin…** in Otium runs them, with its lint, its load and its benchmark.

## License

Apache 2.0: see [LICENSE](LICENSE).
