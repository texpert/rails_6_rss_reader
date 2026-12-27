# rails_6_rss_reader: Agent Entry Point

This repository is a Rails application that reads RSS feeds. It uses PostgreSQL, and shakapacker with webpack for its JavaScript. `.tool-versions` pins Ruby, Node.js and Yarn. The rules below apply to every task.

**Known problems:** read the list at the top of `README.md` before you change the upload, the feed request or the health check. When you fix a problem, remove it from the list in the same PR.

## Purpose

The application is the test bed of an upload pipeline for the feed logo. Keep each step of this pipeline:

1. The browser asks `/s3/params`, the Shrine presign endpoint, for a presign.
2. The browser sends the file directly to the S3 cache bucket (`app/javascript/src/js/fileUpload.js`).
3. When the user saves the feed, the Shrine plugin [shrine-aws-lambda](https://github.com/texpert/shrine-aws-lambda) starts the AWS Lambda function [lambda-image-resize.js](https://github.com/texpert/lambda-image-resize.js).
4. The function resizes the image and stores the versions in the S3 store bucket. Then it sends the result to `PUT /rapi/lambda` (`app/lib/rapi/base.rb`).

Do not replace the direct upload with an upload through the Rails server.

Each environment tests the pipeline in a different way:

- The test environment uses file-system storage, which gives no presign and starts no Lambda function. `spec/feauters/feed_logo_upload_spec.rb` shows how a spec gives a presign and a fake S3 endpoint.
- The development environment uses S3, with the keys of the Rails credentials.
- The Lambda function needs a public URL for its callback. In development, start the server with `NGROK_TUNNEL=true`, which opens an ngrok tunnel. Then open the URL of the tunnel, and not `localhost` (see `README.md`).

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
