# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Feed do
  it { is_expected.to have_db_column(:title) }
  it { is_expected.to have_db_column(:url).with_options(null: false) }

  it { is_expected.to have_db_index(:title).unique(true) }
  it { is_expected.to have_db_index(:url).unique(true) }

  it { is_expected.to have_readonly_attribute(:title) }

  context 'when validations' do
    subject(:feed) { build(:feed) }

    it { is_expected.to validate_presence_of(:url) }

    it { is_expected.to validate_uniqueness_of(:title).case_insensitive }
    it { is_expected.to validate_uniqueness_of(:url).case_insensitive }

    it 'validates url format' do
      feed.url = 'invalid url'

      expect(feed).not_to be_valid
      expect(feed.errors.full_messages).to eq(["Url isn't valid"])
    end

    [
      'example.com/feed.xml', 'exämple.com/feed.xml', ' https://example.com/feed.xml', 'https://example.com/a b',
      'https:///example.com/feed.xml', 'https:////example.com/feed.xml'
    ].each do |url|
      it "refuses the URL #{url.inspect}, which HTTPX cannot request" do
        feed.url = url

        expect(feed).not_to be_valid
        expect(feed.errors).to include(:url)
      end
    end

    # PostgreSQL refuses a longer entry in the unique index of the URL
    it 'refuses a URL of more than 2000 bytes, also when it has fewer characters' do
      feed.url = "https://example.com/#{'é' * 991}"

      expect(feed).not_to be_valid
      expect(feed.errors.full_messages).to eq(['Url is too long (maximum is 2000 bytes)'])
    end

    # The unique index holds a URL of up to about 2690 bytes, so an earlier save can leave such a URL
    it 'accepts a logo change of a feed whose saved URL has more than 2000 bytes' do
      feed.url = "https://example.com/#{'a' * 2400}"
      feed.save!(validate: false)
      feed.logo = { id: 'logo.png', storage: 'cache', metadata: { mime_type: 'image/png' } }.to_json

      expect(feed).to be_valid
    end

    it 'accepts a URL of 2000 bytes' do
      feed.url = "https://example.com/#{'a' * 1980}"

      expect(feed).to be_valid
    end

    # A JSON feed can give such a title, and PostgreSQL refuses a text with a null byte
    it 'refuses a title with a null byte' do
      feed.title = "Example\0feed"

      expect(feed).not_to be_valid
      expect(feed.errors.full_messages).to eq(["Title isn't valid"])
    end

    # PostgreSQL refuses a longer entry in the unique index of the title
    it 'refuses a title of more than 2000 bytes, also when it has fewer characters' do
      feed.title = 'é' * 1001

      expect(feed).not_to be_valid
      expect(feed.errors.full_messages).to eq(['Title is too long (maximum is 2000 bytes)'])
    end

    it 'accepts a logo change of a feed whose saved title has more than 2000 bytes' do
      feed.title = 'a' * 2400
      feed.save!(validate: false)
      feed.logo = { id: 'logo.png', storage: 'cache', metadata: { mime_type: 'image/png' } }.to_json

      expect(feed).to be_valid
    end

    it 'accepts a title of 2000 bytes' do
      feed.title = 'é' * 1000

      expect(feed).to be_valid
    end

    it 'accepts a feed with no title whose URL is the title of another feed' do
      create(:feed, title: 'https://example.com/two.xml')
      feed.assign_attributes(title: nil, url: 'https://example.com/two.xml')

      expect(feed).to be_valid
    end

    it 'accepts a logo that the Lambda function can resize' do
      feed.logo = { id: 'logo.webp', storage: 'cache', metadata: { mime_type: 'image/webp' } }.to_json

      expect(feed).to be_valid
    end

    it 'refuses a logo that is not an image, and keeps the earlier logo' do
      logo = { id: 'logo.png', storage: 'store', metadata: { mime_type: 'image/png' } }.to_json
      feed = create(:feed, logo_data: logo)

      expect(feed.update(logo: { id: 'a.pdf', storage: 'cache', metadata: { mime_type: 'application/pdf' } }.to_json))
        .to be(false)
      expect(feed.errors.full_messages).to eq(['Logo must be a GIF, JPEG, PNG, SVG, TIFF or WebP image'])
      expect(feed.logo.id).to eq('logo.png')
    end

    # The upload script gives the data of a cached file. Only a forged request gives another value.
    [
      'x', '[]', 'null', '{"id":"a.png"}', '{"id":1,"storage":"cache"}',
      '{"id":"a.png","storage":"cache","metadata":[1]}',
      '{"id":"a.png","storage":"cache","metadata":{"mime_type":"image/png","size":1e999}}',
      '{"id":"a.png","storage":"store","metadata":{"mime_type":"image/png"}}',
      '{"original":{"id":"a.png","storage":"cache","metadata":{"mime_type":"image/png"}}}'
    ].each do |value|
      it "refuses the logo value #{value}, and keeps the earlier logo" do
        logo = { id: 'logo.png', storage: 'store', metadata: { mime_type: 'image/png' } }.to_json
        feed = create(:feed, logo_data: logo)

        expect(feed.update(logo: value)).to be(false)
        expect(feed.errors.full_messages).to eq(["Logo isn't valid"])
        expect(feed.logo.id).to eq('logo.png')
      end
    end

    it 'refuses a logo value of white space only' do
      feed.logo = ' '

      expect(feed).not_to be_valid
      expect(feed.errors.full_messages).to eq(["Logo isn't valid"])
    end

    it 'accepts a logo again after a value that it refused' do
      feed.logo = 'x'
      feed.logo = { id: 'logo.webp', storage: 'cache', metadata: { mime_type: 'image/webp' } }.to_json

      expect(feed).to be_valid
    end

    it 'accepts a URL with a letter that is not ASCII' do
      feed.url = 'https://example.com/café.xml'

      expect(feed).to be_valid
    end

    it 'accepts a URL whose domain has a letter that is not ASCII' do
      feed.url = 'https://bücher.de/feed.xml'

      expect(feed).to be_valid
      expect(HTTPX::Session.new.build_request('GET', feed.url).uri.host).to eq('xn--bcher-kva.de')
    end
  end

  describe '#title' do
    it 'gives the URL of a feed with no title, also after a change of the URL' do
      feed = create(:feed, title: nil, url: 'https://example.com/one.xml')
      expect(feed.title).to eq('https://example.com/one.xml')

      feed.update!(url: 'https://example.com/two.xml')
      expect(feed.reload.title).to eq('https://example.com/two.xml')
    end

    it 'gives the title of a feed that has one' do
      expect(build(:feed, title: 'Example feed').title).to eq('Example feed')
    end
  end
end
