# frozen_string_literal: true

# Gives the HTTPX session for each feed request, in FeedCreator and in PostsAggregator.
# A visitor gives the URL of a feed. The session thus refuses an address of a private network or of this computer,
# also as the target of a redirect. A feed URL cannot then reach a service that only the server can reach.
# One limit: when the server has an `http_proxy` or `https_proxy` variable, also with its name in capitals,
# HTTPX sends a feed request through that proxy, and then does not check the address. The proxy must then
# refuse a private address (see README.md).
# The session also limits the time and the size of a feed request. A server that answers slowly, or with a
# response that has no end, cannot then keep a thread of the application busy or fill the disk.
module FeedRequest
  # The seconds that a feed request can take. They include its redirects, and the time that a redirect asks
  # the client to wait.
  TIME_LIMIT = 20

  # The largest response body of a feed request. For a compressed response, HTTPX counts the bytes that it
  # decompresses.
  SIZE_LIMIT = 10.megabytes

  # The options are those of the HTTPX plugin `ssrf_filter`, for example `safe_private_ranges`.
  def self.session(**filter_options)
    HTTPX.plugin(:follow_redirects, max_redirects: 42).plugin(:ssrf_filter, **filter_options)
         .with(timeout: { total_request_timeout: TIME_LIMIT }, max_response_body_size: SIZE_LIMIT)
  end
end
