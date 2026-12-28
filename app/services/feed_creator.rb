# frozen_string_literal: true

# Fetches the feed of the given URL, and saves it with its title. A feed with no title shows its URL (Feed#title).
# It gives a Feed. When the feed is not saved, the Feed has the errors, and keeps the given URL and logo.
# When the feed is saved but the processing of its logo fails, it raises Uploader::PromoteError.
class FeedCreator
  # An error of the feed request or of the feed itself. The form shows its message.
  class FeedError < StandardError
  end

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

    feed.title = fetched_title
    feed.save!(validate: false) if feed.valid?
    feed
  rescue Uploader::PromoteError
    raise
  rescue FeedError => e
    with_error(:base, e.message)
  rescue StandardError => e
    with_application_error(e)
  end

  private

  attr_reader :feed

  def check_params
    feed.errors.add(:url, "isn't valid") unless feed.requestable_url?
    feed.url_size
    feed.logo_attacher.errors.each { |message| feed.errors.add(:logo, message) }
    feed.logo_format
  end

  def fetched_title
    response = FeedRequest.session.get(feed.url)
    raise response.error if response.is_a?(HTTPX::ErrorResponse)
    raise "The feed request failed (#{response.status})" if response.status != 200

    # The XML can have the title on a line of its own. Feedjira then gives the title with that white space.
    # A JSON feed can give a title that is not a String, for example a number.
    Feedjira.parse(response.to_s).title.to_s.squish.presence
  rescue StandardError => e # for example, a network error or a response that is not a feed
    raise FeedError, e.message
  end

  # An error of the application: the log has its message and backtrace, and the form has a general message
  def with_application_error(error)
    cause = "#{error.class}: #{error.message}"
    Rails.logger.error { [cause, *Rails.backtrace_cleaner.clean(error.backtrace)].join("\n") }
    with_error(:base, PageError.text(I18n.t('feeds.create_error'), cause))
  end

  def with_error(attribute, message)
    feed.errors.add(attribute, message)
    feed
  end
end
