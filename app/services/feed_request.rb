# frozen_string_literal: true

# Gives the HTTPX session for each feed request, in FeedCreator and in PostsAggregator.
# A visitor gives the URL of a feed. The session thus refuses an address of a private network or of this computer,
# also as the target of a redirect. A feed URL cannot then reach a service that only the server can reach.
module FeedRequest
  # The options are those of the HTTPX plugin `ssrf_filter`, for example `safe_private_ranges`.
  def self.session(**filter_options)
    HTTPX.plugin(:follow_redirects, max_redirects: 42).plugin(:ssrf_filter, **filter_options)
  end
end
