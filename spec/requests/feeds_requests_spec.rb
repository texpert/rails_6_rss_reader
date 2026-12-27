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

  # In development, Que runs the job of the logo at once, so an error of the Lambda call comes after the save
  context 'when the processing of the logo fails after the save' do
    let(:message) { 'The feed is saved, but its logo is not processed (Lambda is down). Choose the logo again.' }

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
  end
end
