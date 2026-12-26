# frozen_string_literal: true

require 'rails_helper'

RSpec.describe 'Direct upload of the feed logo', :js, type: :feature do
  def file = Rails.public_path.join('icon.png')

  let(:feed) { create(:feed) }
  let(:s3_status) { 204 }
  let(:upload_data) { JSON.parse(find('.upload-data', visible: :hidden).value) }

  # A file-system storage that answers a presign request as the S3 storage does. The URL is that of the fake S3.
  let(:presigning_storage) do
    Class.new(Shrine::Storage::FileSystem) do
      def presign(id, **)
        { method: :post, url: '/fake-s3', fields: { key: "cache/#{id}" } }
      end
    end.new('public', prefix: 'uploads/cache')
  end

  # A Rack application that stores the posted file under its key, as S3 does for a presigned POST request.
  let(:fake_s3) do
    storage = presigning_storage
    status = s3_status

    lambda do |env|
      params = Rack::Request.new(env).params
      storage.upload(params['file'][:tempfile], params['key'].delete_prefix('cache/')) if status == 204

      [status, {}, []]
    end
  end

  around do |example|
    rails_app = Capybara.app
    cache_storage = Shrine.storages[:cache]
    Capybara.app = Rack::URLMap.new('/fake-s3' => fake_s3, '/' => rails_app)
    Shrine.storages[:cache] = presigning_storage
    example.run
  ensure
    Capybara.app = rails_app
    Shrine.storages[:cache] = cache_storage
  end

  before do
    visit edit_feed_path(feed)
    # The script removes the name of the file field, so the field has no name when the script is ready
    find('input.upload-file:not([name])').set(file.to_s)
  end

  after { feed.reload.logo&.delete }

  it 'uploads the file to the presigned URL and gives the cached file to the form' do
    expect(page).to have_css('.upload-preview img[src^="blob:"]')
    expect(upload_data).to include(
      'storage' => 'cache', 'metadata' => { 'size' => file.size, 'filename' => 'icon.png', 'mime_type' => 'image/png' }
    )

    click_button 'Update Feed'

    expect(page).to have_text('Feed was successfully updated')
    expect(feed.reload.logo).to have_attributes(id: upload_data['id'], storage_key: :cache, exists?: true)
  end

  context 'when S3 refuses the upload' do
    let(:s3_status) { 403 }

    it 'shows the error, attaches no file and keeps the form usable' do
      expect(page).to have_css('.upload-error', text: 'The upload failed (403)')
      expect(find('.upload-data', visible: :hidden).value).to be_blank
      expect(page).to have_button('Update Feed', disabled: false)
    end
  end
end
