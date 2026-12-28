# README

> [!WARNING]
> ## Known problems
>
> These problems are open. When you fix one, remove it from this list.
>
> - [ ] **The files in the S3 store bucket have the wrong content type and no file name.** The Lambda function saves each file as `application/octet-stream`, with no `Content-Disposition`. A download gets the S3 key as its name, and a browser cannot show an original SVG logo. Fix `bufferToBucket` in [lambda-image-resize.js](https://github.com/texpert/lambda-image-resize.js): give `ContentType` and `ContentDisposition` to `S3.putObject`.
> - [ ] **`GET /rapi/healthcheck` answers 500.** `Rapi::HealthChecker` calls `Que::Worker.workers`, which Que 2.4.1 does not have. Fix `app/lib/rapi/health_checker.rb`, and add a request spec for the endpoint.
> - [ ] **Behind an HTTP proxy, a feed URL can reach a private network.** When the server has an `http_proxy`, `https_proxy`, `HTTP_PROXY` or `HTTPS_PROXY` variable, HTTPX sends a feed request through that proxy. Its SSRF filter then does not check the address, because the proxy resolves the host. Fix `FeedRequest.session` in `app/services/feed_request.rb`: refuse a feed request that goes through a proxy, or make the proxy refuse a private address.

> [!NOTE]
> When the server runs with `NGROK_TUNNEL=true`, open the URL of the tunnel, and not `localhost`. The session cookie belongs to the host of the tunnel. On `localhost`, each form submit fails with the error "Can't verify CSRF token authenticity".

This README would normally document whatever steps are necessary to get the
application up and running.

Things you may want to cover:

* Ruby version: 3.4.13 (YJIT enabled by default from Ruby 3.3.0)

* Rails version: 8.1.4.1

* Node.js version 26.13.1

* Yarn version: 4.19.0

* System dependencies

* Configuration

* Database creation

* Database initialization

* How to run the test suite

* Services (job queues, cache servers, search engines, etc.)

* Deployment instructions

* ...
