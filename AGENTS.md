# rails_6_rss_reader: Agent Entry Point

This repository is a Rails application that reads RSS feeds. It uses PostgreSQL, and shakapacker with webpack for its JavaScript. `.tool-versions` pins Ruby, Node.js and Yarn. The rules below apply to every task.

## Ground rules

- **Branch first.** Start from the latest `main`, which is the default branch. `master` and `develop` are old branches. Use the prefix `feature/`, `fix/` or `security/`.
- **Specs.** A code change ships with specs. A refactor that keeps the behaviour, and a change of docs or config only, need no spec. Say so when a spec is not feasible.
- **Approval.** Make no commit and no push before the user approves it.
- **Prose.** A reader must understand all prose easily. Write short sentences in the active voice, in British English, with plain words. This applies to code comments, commit messages, PR titles and descriptions, spec descriptions and Markdown files.

## Checks before a push

Run the checks in this order when the branch touches a code file. A code file is any file except a Markdown file.

| Check | Command |
|---|---|
| lint | `bin/rubocop -A`, on the whole repository, before the specs |
| specs | `RAILS_ENV=test bin/rspec <the specs that the branch adds or changes, and the adjacent ones>` |
| dependency audit | `bin/bundle-audit --update`, then `bin/bundle-audit check` |
| brakeman | `bin/brakeman` |

The specs use the database `rails_6_rss_reader_test` of `config/database.yml`. Run one spec run at a time, because every checkout shares that database. Run the whole suite only when the user asks for it.

`bin/brakeman` also fails when a newer Brakeman release exists. If it reports that Brakeman is not the latest version, update the `brakeman` gem.

## CI

The suite workflow is `Rails CI` (`.github/workflows/rails-ci.yml`), which runs on each push. It has three jobs:

- `lint` runs `bin/rubocop`, without the `-A` flag.
- `test` runs `bin/rspec` on the whole suite.
- `security` runs `bin/bundle-audit --update`, `bin/bundle-audit check` and `bin/brakeman`.

Dependabot opens grouped PRs each day for the gems, the JavaScript packages and the GitHub Actions.
