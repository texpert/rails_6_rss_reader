# frozen_string_literal: true

class Feed < ApplicationRecord
  include LambdaUploader::Attachment(:logo)

  attr_readonly :title

  # PostgreSQL keeps each URL and each title in a unique index, and refuses an index entry of more than 2704 bytes.
  # The feed thus refuses a longer new URL or title, and the database raises no error for it.
  # A saved URL or title can be longer than this limit, and the feed stays valid with it.
  INDEXED_BYTES = 2000

  validates :url, presence: true
  # A feed with no title of its own gives its URL as the title (`title` below).
  # The validator must not compare that URL with the titles of the other feeds.
  # PostgreSQL refuses a text with a null byte, so the validator sends no query for such a title.
  # `title_format` gives the error for that title.
  validates :title, uniqueness: { case_sensitive: false },
                    if:         -> { self[:title].present? && self[:title].exclude?("\0") }
  validate :title_format, if: :will_save_change_to_title?
  # PostgreSQL refuses a text with a null byte, so the validator sends no query for such a URL.
  # `url_format` gives the error for that URL.
  validates :url, uniqueness: { case_sensitive: false }, unless: -> { url.to_s.include?("\0") }
  validate :url_format
  validate :url_size, if: :will_save_change_to_url?
  validate :logo_format

  # The order of the feeds list: a feed with no title has the place of its URL.
  # A saved title with no visible character is no title, as in `title` below.
  # One limit, which the design keeps: PostgreSQL decides by the locale of the database which characters are
  # white space. With the locale "C", only ASCII white space counts. A title of a no-break space then keeps
  # its own place, and `title` gives the URL. FeedCreator saves no such title.
  scope :by_title, -> { order(Arel.sql("CASE WHEN title ~ '\\S' THEN title ELSE url END")) }

  # A feed with no title of its own shows its URL as the title. The title thus follows a change of the URL.
  def title = super.presence || url

  # The upload script gives the data of a cached file as the logo. Only a forged request gives another String.
  # Shrine raises for such a value, so the feed keeps its logo and gets an error in place of the exception.
  # An empty String comes from the hidden field of a form with no upload, and Shrine skips it.
  def logo=(value)
    @malformed_logo = value.is_a?(String) && !value.empty? && !file_data?(value)
    super unless @malformed_logo
  rescue Shrine::Error # for example, the file is not in the cache storage
    @malformed_logo = true
  end

  def logo_format
    errors.add(:logo, "isn't valid") if @malformed_logo
  end

  def url_format
    return if requestable_url?

    if Rails.env.test?
      last_host_segment = Addressable::URI.heuristic_parse(url)&.host&.split('.')&.last
      return if %w[example test].include?(last_host_segment)
    end

    errors.add(:url, "isn't valid")
  end

  def url_size
    errors.add(:url, "is too long (maximum is #{INDEXED_BYTES} bytes)") if url.to_s.bytesize > INDEXED_BYTES
  end

  # FeedCreator takes the title from the fetched feed, and a JSON feed can give a title with a null byte.
  def title_format
    saved_title = self[:title].to_s
    errors.add(:title, "isn't valid") if saved_title.include?("\0")
    errors.add(:title, "is too long (maximum is #{INDEXED_BYTES} bytes)") if saved_title.bytesize > INDEXED_BYTES
  end

  # Tells if HTTPX can request the URL. It refuses a URL with no scheme or with a space, for example.
  # Twingly accepts a URL with too many slashes, such as "https:///example.com/feed.xml", and HTTPX finds
  # no host in it.
  # The posts page cannot show the posts of a feed with such a URL.
  def requestable_url?
    return false unless Twingly::URL.parse(url).valid?

    HTTPX::Session.new.build_request('GET', url).uri.host.present?
  rescue StandardError # also a NoMethodError of HTTPX, for a URL with no scheme and a letter that is not ASCII
    false
  end

  private

  # Tells if the value is the JSON of one uploaded file. JSON reads a number such as 1e999 as Infinity,
  # and cannot write that number again. Shrine writes the data as JSON, so such a value is no file data.
  def file_data?(value)
    data = JSON.parse(value)
    JSON.generate(data)
    data.is_a?(Hash) && data['id'].is_a?(String) && data['storage'].is_a?(String) &&
      data.fetch('metadata', {}).is_a?(Hash)
  rescue JSON::JSONError # JSON cannot read the value, or cannot write the data
    false
  end
end
