# frozen_string_literal: true

require 'rails_helper'

RSpec.describe FeedCreator do
  subject(:feed) { described_class.run(params) }

  let(:params) { { url: 'https://example.com/feed.xml' } }
  let(:rss) { '<rss version="2.0"><channel><title>Example feed</title></channel></rss>' }

  def stub_response(status, body = '') = stub_request(instance_double(HTTPX::Response, status:, to_s: body))

  def stub_request(response)
    allow(FeedRequest).to receive(:session).and_return(instance_double(HTTPX::Session, get: response))
  end

  it 'saves the feed with the title of the fetched feed' do
    stub_response(200, rss)

    expect(feed).to be_persisted.and have_attributes(title: 'Example feed', url: params[:url], errors: be_empty)
  end

  it 'saves the title with no white space around it, and with one space between two words' do
    stub_response(200, "<rss version=\"2.0\"><channel><title>\n  Example\n  feed \n</title></channel></rss>")

    expect(feed).to be_persisted.and have_attributes(title: 'Example feed')
  end

  it 'saves a JSON feed whose title is a number with that number as the title' do
    stub_response(200, '{"version":"https://jsonfeed.org/version/1","title":5,"items":[]}')

    expect(feed).to be_persisted.and have_attributes(title: '5')
  end

  # PostgreSQL cannot store such a title. The error names the title, and is no error of the application.
  it 'refuses a JSON feed whose title has a null byte' do
    stub_response(200, '{"version":"https://jsonfeed.org/version/1","title":"Example\u0000feed","items":[]}')

    expect(feed).to be_new_record
    expect(feed.errors.full_messages).to eq(["Title isn't valid"])
  end

  it 'refuses a feed whose title is too long for the unique index of the database' do
    stub_response(200,
                  "<rss version=\"2.0\"><channel><title>#{SecureRandom.alphanumeric(2700)}</title></channel></rss>")

    expect(feed).to be_new_record
    expect(feed.errors.full_messages).to eq(['Title is too long (maximum is 2000 bytes)'])
  end

  it 'saves each feed that has no title with its URL as the title' do
    stub_response(200, '<rss version="2.0"><channel><title> </title></channel></rss>')
    urls = %w[https://example.com/one.xml https://example.com/two.xml]
    feeds = urls.map { |url| described_class.run(url:) }

    expect(feeds).to all(be_persisted)
    expect(feeds.map(&:title)).to eq(urls)
  end

  it 'saves a feed with no title at the earlier URL of another feed with no title' do
    stub_response(200, '<rss version="2.0"><channel></channel></rss>')
    described_class.run(url: 'https://example.com/one.xml').update!(url: 'https://example.com/two.xml')

    expect(feed = described_class.run(url: 'https://example.com/one.xml')).to be_persisted
    expect(Feed.order(:id).map(&:title)).to eq(['https://example.com/two.xml', feed.url])
  end

  it 'gives the validation errors of a feed that exists already' do
    create(:feed, title: 'Example feed')
    stub_response(200, rss)

    expect(feed).to be_new_record
    expect(feed.errors.full_messages).to eq(['Title has already been taken'])
  end

  it 'sends no request for an invalid URL, and gives a feed that keeps the URL' do
    allow(FeedRequest).to receive(:session)
    params[:url] = 'bad url'

    expect(feed).to be_new_record.and have_attributes(url: 'bad url')
    expect(feed.errors.full_messages).to eq(["Url isn't valid"])
    expect(FeedRequest).not_to have_received(:session)
  end

  it 'sends no request for a URL that is too long for the database' do
    allow(FeedRequest).to receive(:session)
    params[:url] = "https://example.com/#{'a' * 1981}"

    expect(feed).to be_new_record
    expect(feed.errors.full_messages).to eq(['Url is too long (maximum is 2000 bytes)'])
    expect(FeedRequest).not_to have_received(:session)
  end

  it 'gives the same error for a URL with no scheme' do
    params[:url] = 'example.com/feed.xml'

    expect(feed).to be_new_record
    expect(feed.errors.full_messages).to eq(["Url isn't valid"])
  end

  it 'refuses a logo that is not an image, and sends no request' do
    allow(FeedRequest).to receive(:session)
    params[:logo] = { id: 'file.pdf', storage: 'cache', metadata: { mime_type: 'application/pdf' } }.to_json

    expect(feed).to be_new_record.and have_attributes(logo: nil)
    expect(feed.errors.full_messages).to eq(['Logo must be a GIF, JPEG, PNG, SVG, TIFF or WebP image'])
    expect(FeedRequest).not_to have_received(:session)
  end

  it 'refuses a logo value that is not the data of a cached file, and sends no request' do
    allow(FeedRequest).to receive(:session)
    params[:logo] = 'x'

    expect(feed).to be_new_record
    expect(feed.errors.full_messages).to eq(["Logo isn't valid"])
    expect(FeedRequest).not_to have_received(:session)
  end

  it 'gives the status of a refused feed request' do
    stub_response(404)

    expect(feed).to be_new_record
    expect(feed.errors.full_messages).to eq(['The feed request failed (404)'])
  end

  context 'when the URL of the feed redirects' do
    let(:params) { { url: "http://127.0.0.1:#{server.port}/old" } }
    let(:target) { '/new' }
    let(:server) do
      # RSpec locks the `let` values while it computes `feed`, so the thread of the server cannot read them
      body = rss
      location = target
      app = lambda do |env|
        env['PATH_INFO'] == '/old' ? [301, { 'location' => location }, []] : [200, {}, [body]]
      end
      FeedServer.first.serve(app)
    end

    # Only a public host is a valid feed URL, and the server of this example runs on this computer.
    # The session refuses an address of this computer too, so the example allows the address of the server.
    before do
      allow(Twingly::URL).to receive(:parse).and_return(instance_double(Twingly::URL, valid?: true))
      allow(FeedRequest).to receive(:session).and_wrap_original do |session|
        session.call(safe_private_ranges: '127.0.0.1')
      end
    end

    it 'saves the feed with the title of the redirect target, and keeps the given URL' do
      expect(feed).to be_persisted.and have_attributes(title: 'Example feed', url: params[:url])
    end

    context 'with an address of a private network as the target' do
      let(:target) { 'http://169.254.169.254/feed.xml' }

      it 'refuses the feed' do
        expect(feed).to be_new_record
        expect(feed.errors.full_messages).to eq(['169.254.169.254 has no allowed IP addresses'])
      end
    end
  end

  context 'when the URL of the feed gives an address of this computer' do
    let(:params) { { url: "http://127.0.0.1:#{server.port}/feed.xml" } }
    let(:requests) { [] }
    let(:server) do
      body = rss
      received = requests
      app = lambda do |env|
        received << env['PATH_INFO']
        [200, {}, [body]]
      end
      FeedServer.first.serve(app)
    end

    before { allow(Twingly::URL).to receive(:parse).and_return(instance_double(Twingly::URL, valid?: true)) }

    it 'refuses the feed and sends no request' do
      expect(feed).to be_new_record
      expect(feed.errors.full_messages).to eq(['127.0.0.1 has no allowed IP addresses'])
      expect(requests).to be_empty
    end
  end

  context 'when the server of the feed is slow or sends too much' do
    let(:params) { { url: "http://127.0.0.1:#{server.port}#{path}" } }
    let(:server) do
      body = rss
      app = lambda do |env|
        case env['PATH_INFO']
          when '/slow'
            sleep 2
            [200, {}, [body]]
          when '/wait' then [301, { 'location' => '/feed', 'retry-after' => '60' }, []]
          when '/large' then [200, {}, [body, ' ' * 2.kilobytes]]
          else [200, {}, [body]]
        end
      end
      FeedServer.first.serve(app)
    end

    # The server of these examples runs on this computer, so the examples allow its address
    before do
      stub_const('FeedRequest::TIME_LIMIT', 0.5)
      stub_const('FeedRequest::SIZE_LIMIT', 1.kilobyte)
      allow(Twingly::URL).to receive(:parse).and_return(instance_double(Twingly::URL, valid?: true))
      allow(FeedRequest).to receive(:session).and_wrap_original do |session|
        session.call(safe_private_ranges: '127.0.0.1')
      end
    end

    context 'with a response that comes after the time limit' do
      let(:path) { '/slow' }

      it 'refuses the feed' do
        expect(feed).to be_new_record
        expect(feed.errors.full_messages).to eq(['Timed out after 0.5 seconds'])
      end
    end

    context 'with a redirect that asks the client to wait longer than the time limit' do
      let(:path) { '/wait' }

      it 'refuses the feed' do
        expect(feed).to be_new_record
        expect(feed.errors.full_messages).to eq(['Timed out after 0.5 seconds'])
      end
    end

    context 'with a response body over the size limit' do
      let(:path) { '/large' }

      it 'refuses the feed' do
        expect(feed).to be_new_record
        expect(feed.errors.full_messages).to eq(['maximum response body size exceeded'])
      end
    end

    context 'with a response inside both limits' do
      let(:path) { '/feed' }

      it 'saves the feed' do
        expect(feed).to be_persisted
      end
    end
  end

  context 'with an error of the application' do
    let(:message) { 'The feed is not saved, because the application has an error.' }

    before do
      stub_response(200, rss)
      create(:feed, url: params[:url])
      # The feed passes the validation, so the unique index of the database refuses it, as for two requests at one time
      allow(Feed).to receive(:new).and_wrap_original do |new_feed, *args|
        new_feed.call(*args).tap { |record| allow(record).to receive(:valid?).and_return(true) }
      end
    end

    it 'gives a general message, and logs the error with its backtrace' do
      logged = []
      allow(Rails.logger).to receive(:error) { |*messages, &text| logged << (text ? text.call : messages.first) }

      expect(feed).to be_new_record
      expect(feed.errors.full_messages).to eq([message])
      expect(logged).to include(
        a_string_starting_with('ActiveRecord::RecordNotUnique: ').and(match(%r{^app/services/feed_creator\.rb:\d+}))
      )
    end

    it 'also names the cause in the message in development' do
      allow(Rails.env).to receive(:development?).and_return(true)

      expect(feed.errors.full_messages)
        .to contain_exactly(a_string_starting_with("#{message} (ActiveRecord::RecordNotUnique: "))
    end
  end

  it 'gives the message of a network error' do
    request = instance_double(HTTPX::Request, response: nil, options: nil, log_exception: nil, 'connection=': nil)
    stub_request(HTTPX::ErrorResponse.new(request, SocketError.new('unknown host')))

    expect(feed).to be_new_record
    expect(feed.errors.full_messages).to eq(['unknown host'])
  end

  it 'gives the message of a response that is not a feed' do
    stub_response(200, '<html></html>')

    expect(feed).to be_new_record
    expect(feed.errors.full_messages).to contain_exactly(/No valid parser/)
  end
end
