# frozen_string_literal: true

class Feed < ApplicationRecord
  include LambdaUploader::Attachment(:logo)

  attr_readonly :title

  validates :url, presence: true
  validates :title, :url, uniqueness: { case_sensitive: false }
  validate :url_format

  def url_format
    return if requestable_url?

    if Rails.env.test?
      last_host_segment = Addressable::URI.heuristic_parse(url)&.host&.split('.')&.last
      return if %w[example test].include?(last_host_segment)
    end

    errors.add(:url, "#{@url} isn't valid")
  end

  # The posts page requests all the feeds in one call. One URL that HTTPX refuses, such as a URL with no scheme or
  # with a space, makes that page show no posts of any feed.
  def requestable_url?
    return false unless Twingly::URL.parse(url).valid?

    HTTPX::Session.new.build_request('GET', url)
    true
  rescue StandardError # also a NoMethodError of HTTPX, for a URL with no scheme and a letter that is not ASCII
    false
  end
end
