# frozen_string_literal: true

require 'rails_helper'

RSpec.describe PostsAggregator do
  subject(:result) { described_class.run(params) }

  let(:params) { {} }

  # The feeds of a real server: the path of a URL names the feed
  let(:server) do
    item = ->(title, date) { "<item><title>#{title}</title>#{date && "<pubDate>#{date}</pubDate>"}</item>" }
    rss = ->(*items) { "<rss version=\"2.0\"><channel><title>Feed</title>#{items.join}</channel></rss>" }
    pages = {
      '/old'     => rss.call(item.call('Old post', 'Mon, 01 Jan 2024 00:00:00 GMT')),
      '/new'     => rss.call(item.call('New post', 'Wed, 01 Jan 2025 00:00:00 GMT')),
      '/no-date' => rss.call(item.call('Post with no date', nil)),
      '/no-feed' => '<html><body>This domain is for sale</body></html>'
    }
    Capybara::Server.new(->(env) { [200, {}, [pages.fetch(env['PATH_INFO'])]] }).boot
  end

  # The session refuses an address of this computer, so the examples allow the address of the server
  before do
    allow(FeedRequest).to receive(:session).and_wrap_original do |session|
      session.call(safe_private_ranges: '127.0.0.1')
    end
  end

  # Only a public host is a valid feed URL, and the server runs on this computer
  def save_feed(path)
    build(:feed, url: "http://127.0.0.1:#{server.port}#{path}").tap { |feed| feed.save!(validate: false) }
  end

  it 'gives the posts of all feeds, the newest post first' do
    %w[/old /new].each { |path| save_feed(path) }

    expect(result.map(&:title)).to eq(['New post', 'Old post'])
  end

  it 'gives a post with no date after the other posts' do
    %w[/no-date /old /new].each { |path| save_feed(path) }

    expect(result.map(&:title)).to eq(['New post', 'Old post', 'Post with no date'])
  end

  it 'gives the posts of the other feeds when a site answers with a page that is not a feed' do
    %w[/no-feed /old].each { |path| save_feed(path) }

    expect(result.map(&:title)).to eq(['Old post'])
  end

  it 'gives no posts and no error when no feed exists' do
    expect(result).to eq([])
  end

  it 'gives the error when no feed gives a post' do
    save_feed('/no-feed')

    expect(result.errors.messages[:exception]).to include('No valid parser')
  end

  it 'gives the posts of the other feeds when a server refuses the connection' do
    save_feed('/old')
    build(:feed, url: 'http://127.0.0.1:1/feed').save!(validate: false) # No server uses this port

    expect(result.map(&:title)).to eq(['Old post'])
  end

  # The slow feed has a server of its own. HTTPX sends the requests of one host on one connection,
  # so a slow feed also stops the feeds that wait behind it on that host.
  it 'gives the posts of the other feeds when a server answers after the time limit' do
    stub_const('FeedRequest::TIME_LIMIT', 0.5)
    slow_server = Capybara::Server.new(->(_env) { sleep(2) && [200, {}, ['']] }).boot
    build(:feed, url: "http://127.0.0.1:#{slow_server.port}/feed").save!(validate: false)
    save_feed('/old')

    expect(result.map(&:title)).to eq(['Old post'])
  end

  it 'gives the error, and no posts, for a feed on an address of this computer' do
    allow(FeedRequest).to receive(:session).and_call_original
    save_feed('/old')

    expect(result.errors.messages[:exception]).to eq('127.0.0.1 has no allowed IP addresses')
  end

  it 'names each broken feed in the log' do
    logged = []
    allow(Rails.logger).to receive(:error) { |*messages, &message| logged << (message ? message.call : messages.first) }
    url = save_feed('/no-feed').url
    build(:feed, url: 'http://127.0.0.1:1/feed').save!(validate: false) # No server uses this port
    result

    expect(logged).to include("#{url}: No valid parser for XML.", a_string_starting_with('http://127.0.0.1:1/feed: '))
  end

  it 'gives only the posts of the feed with the given id' do
    save_feed('/old')
    params[:feed_id] = save_feed('/new').id

    expect(result.map(&:title)).to eq(['New post'])
  end
end
