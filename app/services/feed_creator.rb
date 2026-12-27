# frozen_string_literal: true

# Fetches the feed of the given URL, and saves it with its title, or with the URL when the feed has no title.
# It gives a Feed. When the feed is not saved, the Feed has the errors, and keeps the given URL and logo.
# When the feed is saved but the processing of its logo fails, it raises Uploader::PromoteError.
class FeedCreator
  def self.run(params)
    new(params).run
  end

  def initialize(params)
    @params = params
    @feed = Feed.new
  end

  def run
    feed.assign_attributes(@params)
    check_params
    return feed if feed.errors.any?

    response = HTTPX.plugin(:follow_redirects, max_redirects: 42).get(feed.url) # as PostsAggregator does
    raise response.error if response.is_a?(HTTPX::ErrorResponse)
    return with_error(:base, "The feed request failed (#{response.status})") if response.status != 200

    feed.title = title_of(response)
    feed.save!(validate: false) if feed.valid?
    feed
  rescue Uploader::PromoteError
    raise
  rescue StandardError => e
    with_error(:base, e.message)
  end

  private

  attr_reader :feed

  def check_params
    feed.errors.add(:url, "isn't valid") unless feed.requestable_url?
    feed.logo_attacher.errors.each { |message| feed.errors.add(:logo, message) }
  end

  def title_of(response)
    Feedjira.parse(response.to_s).title.presence || feed.url
  end

  def with_error(attribute, message)
    feed.errors.add(attribute, message)
    feed
  end
end
