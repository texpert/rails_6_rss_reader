# frozen_string_literal: true

class PostsAggregator
  def self.run(...)
    new(...).run
  end

  Errors = Struct.new(:messages)

  def initialize(params)
    @params = params
    @errors = Errors.new({})
  end

  attr_reader :errors

  def run
    posts = posts_of(feeds_urls)
    return self if posts.empty? && errors.messages.any?

    posts.sort_by { |post| post.published || Time.zone.at(0) }.reverse
  rescue StandardError => e # an error of the application: the log has its message and backtrace
    Rails.logger.error { ["#{e.class}: #{e.message}", *Rails.backtrace_cleaner.clean(e.backtrace)].join("\n") }
    errors.messages[:exception] = PageError.text(I18n.t('posts.index_error'), "#{e.class}: #{e.message}")
    self
  end

  private

  def feeds_urls
    feed_id = @params[:feed_id]
    feed_id ? Feed.where(id: feed_id).pluck(:url) : Feed.pluck(:url)
  end

  # HTTPX can raise for the whole call because of one feed, for example when a server refuses the connection.
  # Each feed then gets a call of its own, so the page still shows the posts of the other feeds.
  def posts_of(urls)
    return [] if urls.empty?

    responses = *FeedRequest.session.get(*urls)
    responses.zip(urls).flat_map { |response, url| entries(response, url) }
  rescue StandardError => e
    return urls.flat_map { |url| posts_of([url]) } if urls.many?

    add_error(e, urls.first)
  end

  def entries(response, url)
    raise response.error if response.is_a?(HTTPX::ErrorResponse)
    raise "The feed request failed (#{response.status})" if response.status != 200

    Feedjira.parse(response.to_s).entries
  rescue StandardError => e # for example, the response is not a feed
    add_error(e, url)
  end

  # Gives no posts in place of the posts of the feed, and names the feed in the log
  def add_error(error, url)
    errors.messages[:exception] = error.message
    Rails.logger.error { "#{url}: #{error.message}" }
    []
  end
end
