# frozen_string_literal: true

require 'rails_helper'

RSpec.describe 'Posts' do
  let(:post1) { Feedjira::Parser::RSSEntry.new(title: 'Post #1 Title') }
  let(:post2) { Feedjira::Parser::RSSEntry.new(title: 'Post #2 Title') }

  describe 'GET #index' do
    before do
      allow(PostsAggregator).to receive(:run).and_return([post1, post2])

      get posts_path
    end

    it 'calls the PostsAggregator' do
      expect(PostsAggregator).to have_received(:run)
    end

    it 'returns a successful response' do
      expect(response).to be_successful
    end

    it 'renders the index template' do
      expect(response.body).to include(post1.title, post2.title)
    end
  end

  describe 'GET #index for one feed' do
    before { allow(PostsAggregator).to receive(:run).and_return([post1]) }

    it 'shows the posts of a feed that exists' do
      get feed_posts_path(create(:feed))

      expect(response).to be_successful
      expect(response.body).to include(post1.title)
    end

    it 'answers 404 for a feed that does not exist, and requests no feed' do
      get feed_posts_path(feed_id: 0)

      expect(response).to have_http_status(:not_found)
      expect(PostsAggregator).not_to have_received(:run)
    end
  end

  it 'links a post only when its address is an http or https address' do
    posts = [Feedjira::Parser::RSSEntry.new(title: 'Web post', url: ' https://example.com/post '),
             Feedjira::Parser::RSSEntry.new(title: 'Script post', url: 'javascript:alert(document.domain)')]
    allow(PostsAggregator).to receive(:run).and_return(posts)
    get posts_path

    expect(css_select('tbody a').map { |link| [link.text, link['href']] }).to eq([['Web post', 'https://example.com/post']])
    expect(css_select('tbody td').map { |cell| cell.text.strip }).to eq(['Web post', 'Script post'])
  end

  it 'shows the message of the error when no feed gives a post' do
    create(:feed)
    page = instance_double(HTTPX::Response, status: 200, to_s: '<html></html>')
    allow(FeedRequest).to receive(:session).and_return(instance_double(HTTPX::Session, get: page))
    get posts_path

    expect(css_select('.alert-danger p').text.strip).to eq('No valid parser for XML.')
  end
end
