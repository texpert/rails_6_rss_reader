# frozen_string_literal: true

class Feed < ApplicationRecord
  include LambdaUploader::Attachment(:logo)

  attr_readonly :title

  validates :url, presence: true
  validates :title, :url, uniqueness: { case_sensitive: false }
  validate :url_format

  # The order of the feeds list: a feed with no title has the place of its URL.
  # A saved title with no visible character is no title, as in `title` below.
  scope :by_title, -> { order(Arel.sql("CASE WHEN title ~ '\\S' THEN title ELSE url END")) }

  # A feed with no title of its own shows its URL as the title. The title thus follows a change of the URL.
  def title = super.presence || url

  def url_format
    return if requestable_url?

    if Rails.env.test?
      last_host_segment = Addressable::URI.heuristic_parse(url)&.host&.split('.')&.last
      return if %w[example test].include?(last_host_segment)
    end

    errors.add(:url, "isn't valid")
  end

  # Tells if HTTPX can request the URL. It refuses a URL with no scheme or with a space, for example.
  # The posts page cannot show the posts of a feed with such a URL.
  def requestable_url?
    return false unless Twingly::URL.parse(url).valid?

    HTTPX::Session.new.build_request('GET', url)
    true
  rescue StandardError # also a NoMethodError of HTTPX, for a URL with no scheme and a letter that is not ASCII
    false
  end
end
