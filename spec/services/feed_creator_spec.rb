# frozen_string_literal: true

require 'rails_helper'

RSpec.describe FeedCreator do
  subject(:feed) { described_class.run(params) }

  let(:params) { { url: 'https://example.com/feed.xml' } }
  let(:rss) { '<rss version="2.0"><channel><title>Example feed</title></channel></rss>' }

  def stub_response(status, body = '')
    allow(HTTPX).to receive(:get).and_return(instance_double(HTTPX::Response, status:, to_s: body))
  end

  it 'saves the feed with the title of the fetched feed' do
    stub_response(200, rss)

    expect(feed).to be_persisted.and have_attributes(title: 'Example feed', url: params[:url], errors: be_empty)
  end

  it 'gives the validation errors of a feed that exists already' do
    create(:feed, title: 'Example feed')
    stub_response(200, rss)

    expect(feed).to be_new_record
    expect(feed.errors.full_messages).to eq(['Title has already been taken'])
  end

  it 'sends no request for an invalid URL, and gives a feed that keeps the URL' do
    allow(HTTPX).to receive(:get)
    params[:url] = 'bad url'

    expect(feed).to be_new_record.and have_attributes(url: 'bad url')
    expect(feed.errors.full_messages).to eq(["Url isn't valid"])
    expect(HTTPX).not_to have_received(:get)
  end

  it 'gives the status of a refused feed request' do
    stub_response(404)

    expect(feed).to be_new_record
    expect(feed.errors.full_messages).to eq(['The feed request failed (404)'])
  end

  it 'gives the message of a network error' do
    request = instance_double(HTTPX::Request, response: nil, options: nil, log_exception: nil, 'connection=': nil)
    allow(HTTPX).to receive(:get).and_return(HTTPX::ErrorResponse.new(request, SocketError.new('unknown host')))

    expect(feed).to be_new_record
    expect(feed.errors.full_messages).to eq(['unknown host'])
  end

  it 'gives the message of a response that is not a feed' do
    stub_response(200, '<html></html>')

    expect(feed).to be_new_record
    expect(feed.errors.full_messages).to contain_exactly(/No valid parser/)
  end
end
