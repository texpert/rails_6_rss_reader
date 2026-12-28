# frozen_string_literal: true

require 'rails_helper'

RSpec.describe 'Feeds' do
  let!(:feed1) { create(:feed, title: 'Feed #1') }
  let!(:feed2) { create(:feed, title: 'Feed #2') }

  describe 'GET #index' do
    before { get feeds_path }

    it 'returns a successful response' do
      expect(response).to be_successful
    end

    it 'renders the index template' do
      expect(response.body).to include(feed1.title, feed1.url, feed2.title, feed2.url)
    end
  end

  it 'lists a feed with no title at the place of its URL' do
    create(:feed, title: 'zebra')
    create(:feed, title: nil, url: 'https://example.com/untitled.xml')
    get feeds_path

    titles = css_select('tbody tr td:first-child').map { |cell| cell.text.strip }
    expect(titles).to eq(['Feed #1', 'Feed #2', 'https://example.com/untitled.xml', 'zebra'])
  end

  it 'lists a feed whose saved title has no visible character at the place of its URL' do
    create(:feed, title: ' ', url: 'https://example.com/blank.xml')
    get feeds_path

    titles = css_select('tbody tr td:first-child').map { |cell| cell.text.strip }
    expect(titles).to eq(['Feed #1', 'Feed #2', 'https://example.com/blank.xml'])
  end

  it 'ignores a title in an update request, because the title of a feed is read-only' do
    patch feed_path(feed1), params: { feed: { title: 'Other title', url: feed1.url } }

    expect(response).to redirect_to(feed_path(feed1))
    expect(feed1.reload.title).to eq('Feed #1')
  end

  it 'shows an error for a logo value that is not the data of a cached file' do
    patch feed_path(feed1), params: { feed: { logo: 'x' } }

    expect(response).to have_http_status(:unprocessable_content)
    expect(css_select('.alert-danger li').map(&:text)).to eq(["Logo isn't valid"])
  end

  it 'shows an error for a URL with a null byte, which PostgreSQL refuses in a query' do
    patch feed_path(feed1), params: { feed: { url: "https://example.com/a\0b" } }

    expect(response).to have_http_status(:unprocessable_content)
    expect(css_select('.alert-danger li').map(&:text)).to eq(["Url isn't valid"])
  end

  it 'shows an error for a URL that is too long for the unique index of the database' do
    patch feed_path(feed1), params: { feed: { url: "https://example.com/#{SecureRandom.alphanumeric(2700)}" } }

    expect(response).to have_http_status(:unprocessable_content)
    expect(css_select('.alert-danger li').map(&:text)).to eq(['Url is too long (maximum is 2000 bytes)'])
  end

  # In development, Que runs the job of the logo at once, so an error of the Lambda call comes after the save
  context 'when the processing of the logo fails after the save' do
    let(:message) { 'The feed is saved, but its logo is not processed. Choose the logo again.' }

    def logo(id) = { id:, storage: 'cache', metadata: { mime_type: 'image/png' } }.to_json

    before { allow(PromoteJob).to receive(:enqueue).and_raise('Lambda is down') }

    it 'opens the edit page of the new feed with the error' do
      rss = '<rss version="2.0"><channel><title>New feed</title></channel></rss>'
      http_response = instance_double(HTTPX::Response, status: 200, to_s: rss)
      allow(FeedRequest).to receive(:session).and_return(instance_double(HTTPX::Session, get: http_response))
      post feeds_path, params: { feed: { url: 'https://example.com/feed.xml', logo: logo('new.png') } }

      expect(response).to redirect_to(edit_feed_path(Feed.find_by!(title: 'New feed')))
      follow_redirect!
      expect(response.body).to include(message)
    end

    it 'opens the edit page of an updated feed, and starts the processing again for the next logo' do
      patch feed_path(feed1), params: { feed: { logo: logo('first.png') } }
      expect(response).to redirect_to(edit_feed_path(feed1))
      expect(flash[:alert]).to eq(message)

      allow(PromoteJob).to receive(:enqueue)
      patch feed_path(feed1), params: { feed: { logo: logo('second.png') } }
      expect(response).to redirect_to(feed_path(feed1))
      expect(PromoteJob).to have_received(:enqueue).with(any_args, include('id' => 'second.png'))
    end

    it 'also names the cause on the edit page in development' do
      allow(Rails.env).to receive(:development?).and_return(true)
      patch feed_path(feed1), params: { feed: { logo: logo('first.png') } }

      expect(flash[:alert]).to eq("#{message} (Lambda is down)")
    end

    it 'logs the class, the message and the backtrace of the error of the processing' do
      logged = []
      allow(Rails.logger).to receive(:error) { |*messages, &message|
        logged << (message ? message.call : messages.first)
      }
      patch feed_path(feed1), params: { feed: { logo: logo('first.png') } }

      expect(logged).to include(
        a_string_starting_with("The logo of Feed #{feed1.id} is not processed: RuntimeError: Lambda is down")
          .and(match(%r{^app/uploaders/uploader\.rb:\d+}))
      )
    end

    context 'with the logo in the cache storage' do
      # The file that the upload script sends to the cache storage
      let(:cached_file) do
        LambdaUploader.upload(StringIO.new('logo'), :cache, metadata: { 'mime_type' => 'image/png' })
      end

      after { FileUtils.rm_f(cached_file.storage.path(cached_file.id)) }

      it 'removes the logo from the feed and from the cache storage, so the edit page shows no logo' do
        patch feed_path(feed1), params: { feed: { logo: cached_file.to_json } }

        expect(feed1.reload.logo).to be_nil
        expect(cached_file.exists?).to be(false)
        follow_redirect!
        assert_select('.upload-preview img') { |images| expect(images.first['src']).to be_blank }
      end

      it 'removes the logo from the feed when the cache storage cannot delete the file' do
        allow(cached_file.storage).to receive(:delete).and_raise('S3 is down')
        patch feed_path(feed1), params: { feed: { logo: cached_file.to_json } }

        expect(response).to redirect_to(edit_feed_path(feed1))
        expect(flash[:alert]).to eq(message)
        expect(feed1.reload.logo).to be_nil
      end
    end
  end

  # In development, Que also runs the delete job of a logo at once
  context 'when the delete job of a stored logo fails' do
    let(:feed) do
      create(:feed, logo_data: { id: 'old.png', storage: 'store', metadata: { mime_type: 'image/png' } }.to_json)
    end

    before { allow(DeleteJob).to receive(:enqueue).and_raise('S3 is down') }

    it 'opens the edit page with the error after a logo change, and removes the new logo from the feed' do
      new_logo = { id: 'new.png', storage: 'cache', metadata: { mime_type: 'image/png' } }.to_json
      patch feed_path(feed), params: { feed: { logo: new_logo } }

      expect(response).to redirect_to(edit_feed_path(feed))
      expect(flash[:alert]).to eq('The feed is saved, but its logo is not processed. Choose the logo again.')
      expect(feed.reload.logo).to be_nil
    end

    it 'destroys the feed, and logs the error of the delete job' do
      logged = []
      allow(Rails.logger).to receive(:error) { |*messages, &message|
        logged << (message ? message.call : messages.first)
      }
      delete feed_path(feed)

      expect(response).to redirect_to(feeds_url)
      expect(flash[:notice]).to eq('Feed was successfully destroyed')
      expect(Feed).not_to exist(feed.id)
      expect(logged).to include(
        a_string_starting_with("The logo of Feed #{feed.id} is not deleted: RuntimeError: S3 is down")
      )
    end
  end
end
