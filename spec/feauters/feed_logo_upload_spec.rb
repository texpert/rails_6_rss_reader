# frozen_string_literal: true

require 'rails_helper'

# Capybara starts a server and a browser for each application object. This object is the same for all the examples,
# so they share one server and one browser. It passes each request to the Rack applications of the current example.
module UploadSpecApp
  class << self
    attr_accessor :current

    delegate :call, to: :current
  end
end

RSpec.describe 'Direct upload of the feed logo', :js, type: :feature do
  def file = Rails.public_path.join('icon.png')
  def upload_data = JSON.parse(find('.upload-data', visible: :hidden).value)

  # The Rack application of each path on the Capybara server
  def rack_apps = { '/fake-s3' => fake_s3, '/' => Rails.application }

  let(:feed) { create(:feed) }
  let(:s3_status) { 204 }
  # The fake S3 answers at once when this queue is closed. With an open queue, it answers after the example closes it.
  let(:s3_gate) { Queue.new.close }

  # A file-system storage that answers a presign request as the S3 storage does. The URL is that of the fake S3.
  # It has the directory of the cache storage in config/initializers/shrine.rb: an uploader class that is already
  # loaded keeps its own copy of the storages, and reads the file through that storage.
  let(:presigning_storage) do
    Class.new(Shrine::Storage::FileSystem) do
      def presign(id, content_type:, **)
        { method: :post, url: '/fake-s3', fields: { key: "cache/#{id}", 'Content-Type': content_type } }
      end
    end.new('public', prefix: 'uploads/cache')
  end

  # A Rack application that stores the posted file under its key, as S3 does for a presigned POST request.
  let(:fake_s3) do
    storage = presigning_storage
    status = s3_status
    gate = s3_gate

    lambda do |env|
      gate.pop
      params = Rack::Request.new(env).params
      storage.upload(params['file'][:tempfile], params['key'].delete_prefix('cache/')) if status == 204

      [status, {}, []]
    end
  end

  around do |example|
    rails_app = Capybara.app
    cache_storage = Shrine.storages[:cache]
    UploadSpecApp.current = Rack::URLMap.new(rack_apps)
    Capybara.app = UploadSpecApp
    Shrine.storages[:cache] = presigning_storage
    example.run
  ensure
    Capybara.app = rails_app
    Shrine.storages[:cache] = cache_storage
  end

  # The script removes the name of the file field, so the field has no name when the script is ready
  def choose_file = find('input.upload-file:not([name])').set(file.to_s)

  before do
    visit edit_feed_path(feed)
    choose_file
  end

  after { presigning_storage.clear! }

  it 'uploads the file to the presigned URL and gives the cached file to the form' do
    expect(page).to have_css('.upload-preview img[src^="blob:"]')
    uploaded_file = upload_data
    expect(uploaded_file).to include(
      'storage' => 'cache', 'metadata' => { 'size' => file.size, 'filename' => 'icon.png', 'mime_type' => 'image/png' }
    )

    click_button 'Update Feed'

    expect(page).to have_text('Feed was successfully updated')
    expect(feed.reload.logo).to have_attributes(id: uploaded_file['id'], storage_key: :cache, exists?: true)
  end

  context 'when the update of the feed is invalid' do
    before do
      find('.upload-preview img[src^="blob:"]') # The script shows the preview at the end of the upload
      fill_in 'Url', with: 'bad url'
      click_button 'Update Feed'
    end

    it 'shows the error and keeps the uploaded logo for the next submit' do
      expect(page).to have_css('.alert-danger', text: "Url isn't valid")
      logo_id = upload_data['id']
      fill_in 'Url', with: feed.url
      click_button 'Update Feed'

      expect(page).to have_text('Feed was successfully updated')
      expect(feed.reload.logo.id).to eq(logo_id)
    end

    it 'uploads another file from the new page directly to S3' do
      expect(page).to have_css('.alert-danger')
      logo_id = upload_data['id']
      find('input.upload-file:not([name])').set(file.to_s)

      expect(page).to have_css('.upload-preview img[src^="blob:"]')
      expect(upload_data['id']).not_to eq(logo_id)
    end
  end

  context 'when a new feed is invalid' do
    before do
      find('.upload-preview img[src^="blob:"]') # The upload of the edit page is complete
      visit new_feed_path
      find('input.upload-file:not([name])').set(file.to_s)
      find('.upload-preview img[src^="blob:"]')
      fill_in 'Url', with: 'bad url'
      click_button 'Create Feed'
    end

    it 'shows the error and keeps the URL and the uploaded logo for the next submit' do
      rss = '<rss version="2.0"><channel><title>Example feed</title></channel></rss>'
      response = instance_double(HTTPX::Response, status: 200, to_s: rss)
      allow(FeedRequest).to receive(:session).and_return(instance_double(HTTPX::Session, get: response))

      expect(page).to have_css('.alert-danger', text: "Url isn't valid")
      expect(page).to have_field('Url', with: 'bad url')
      logo_id = upload_data['id']
      fill_in 'Url', with: 'https://example.com/feed.xml'
      click_button 'Create Feed'

      expect(page).to have_text('Feed was successfully created')
      expect(Feed.find_by(title: 'Example feed').logo.id).to eq(logo_id)
    end
  end

  context 'when the user then chooses a file that is not an image' do
    it 'shows the error, uploads nothing and keeps the earlier logo' do
      expect(page).to have_css('.upload-preview img[src^="blob:"]')
      allow(presigning_storage).to receive(:upload).and_call_original
      find('.upload-file').set(Rails.public_path.join('robots.txt').to_s)

      expect(page).to have_css('.upload-error', text: 'Logo must be a GIF, JPEG, PNG, SVG, TIFF or WebP image')
      expect(page).to have_css('.upload-preview img[src^="blob:"]')
      expect(upload_data['metadata']).to include('filename' => 'icon.png')
      expect(presigning_storage).not_to have_received(:upload)
    end
  end

  context 'when the browser does not know the type of the file' do
    def file = Rails.root.join('tmp/logo.unknown').tap { |path| path.binwrite('RIFF') }

    let(:presigning_storage) do
      super().tap do |storage|
        storage.define_singleton_method(:presign) { |id, **| super(id, content_type: 'image/webp') }
      end
    end

    after { file.delete }

    it 'gives the content type of the presign to the form' do
      expect(page).to have_field(class: 'upload-data', type: :hidden, with: %r{"mime_type":"image/webp"})
    end
  end

  context 'when the browser cannot show the image, as Chrome with a TIFF logo' do
    def file = Rails.root.join('tmp/logo.tiff').tap { |path| path.binwrite("II*\0") }

    after { file.delete }

    it 'shows no broken image after the upload, and none in the form that the server renders' do
      expect(page).to have_field(class: 'upload-data', type: :hidden, with: %r{"mime_type":"image/tiff"})
      expect(page).to have_css('.upload-preview img[src^="blob:"]', visible: :hidden)

      fill_in 'Url', with: 'bad url'
      click_button 'Update Feed'

      expect(page).to have_css('.alert-danger')
      expect(page).to have_css('.upload-preview img[src*="/uploads/cache/"]', visible: :hidden)
    end
  end

  context 'when the user leaves the page during the upload' do
    let(:s3_gate) { Queue.new }
    let(:s3_status) { 403 } # The fake S3 then stores no file after the end of the example

    after { s3_gate.close }

    it 'stops the upload, and gives a usable form when the user goes back' do
      expect(page).to have_button('Update Feed', disabled: true)
      expect(page).to have_css('.progress-bar[aria-valuenow="100"]') # The browser sent the file, and waits for S3
      # Records a stopped request in the window, which Turbo keeps for the next page
      page.execute_script(<<~JS)
        const abort = XMLHttpRequest.prototype.abort
        XMLHttpRequest.prototype.abort = function () { window.uploadStopped = true; abort.call(this) }
      JS

      click_link 'Back'
      expect(page).to have_no_css('.upload-file')
      expect(page.evaluate_script('window.uploadStopped')).to be(true)
      page.go_back

      expect(page).to have_button('Update Feed', disabled: false)
      expect(page).to have_field(type: 'file', disabled: false)
      expect(page).to have_no_css('.upload-progress')
      expect(find('.upload-file').value).to be_blank # The file never reached S3
      expect(page).to have_no_css('.upload-error')
    end
  end

  context 'when the user opens the form again, and the answer of the server is slow' do
    # The application answers a request for the edit page after 3 seconds, when the example asks for it
    def slow_edit = @slow_edit ||= { on: false }

    def rack_apps
      slow = slow_edit
      delayed = lambda do |env|
        sleep 3 if slow[:on] && env['PATH_INFO'].end_with?('/edit')
        Rails.application.call(env)
      end

      super.merge('/' => delayed)
    end

    # The example chooses no file
    def choose_file = nil

    # Turbo can show the copy of the form that it kept, before the answer of the server arrives. The answer
    # then replaces the copy, so a file that the user chose in the copy would be lost with no message.
    it 'shows no copy of the form before the answer, so the user can choose no file in a copy' do
      expect(page).to have_css('input.upload-file:not([name])')
      click_link 'Back'
      expect(page).to have_no_css('.upload-file')

      slow_edit[:on] = true
      click_link 'Edit'
      sleep 1 # Turbo shows a copy at once, and the answer of the server arrives after 3 seconds
      expect(page).to have_no_css('.upload-file', wait: 0)
      expect(page).to have_css('input.upload-file:not([name])', wait: 10)
    end
  end

  context 'when the user goes back to the form after an upload' do
    it 'uploads the next file once' do
      expect(page).to have_css('.upload-preview img[src^="blob:"]')
      first_upload = find('.upload-data', visible: :hidden).value
      click_link 'Back'
      expect(page).to have_no_css('.upload-file')
      page.go_back # Turbo sends `turbo:render` and `turbo:load`

      allow(presigning_storage).to receive(:presign).and_call_original
      find('input.upload-file:not([name])').set(file.to_s)
      expect(page).to have_no_field(class: 'upload-data', type: :hidden, with: first_upload)
      expect(presigning_storage).to have_received(:presign).once
    end
  end

  context 'when an upload stalls' do
    let(:s3_status) { 403 } # The fake S3 then stores no file after the end of the example
    # The fake S3 answers the first upload at once, and the second upload only after the example
    let(:s3_gate) { Queue.new.push(:answer) }

    after { s3_gate.close }

    it 'stops the upload after the time limit, shows the error and keeps the form usable' do
      expect(page).to have_css('.upload-error', text: 'The upload failed (403)')
      page.execute_script("document.querySelector('.upload-file').dataset.stallSeconds = '2'")
      find('.upload-file').set(file.to_s)

      expect(page).to have_css('.upload-error', text: 'The upload stopped after 2 seconds with no progress', wait: 10)
      expect(page).to have_button('Update Feed', disabled: false)
      expect(page).to have_field(type: 'file', disabled: false)
    end
  end

  context 'when the user uploads a second logo' do
    def other_file = Rails.root.join('tmp/other-logo.png').tap { |path| FileUtils.cp(file, path) }

    # Writes "kept" or "released" into a data attribute of the page: a request for a released object URL fails
    def read_state_of(preview, attribute)
      page.execute_script(<<~JS, preview, attribute)
        fetch(arguments[0]).then(() => 'kept', () => 'released')
          .then(state => { document.body.dataset[arguments[1]] = state })
      JS
    end

    after { other_file.delete }

    it 'releases the object URL of the first preview, and keeps that of the second preview' do
      first_preview = find('.upload-preview img[src^="blob:"]')[:src]
      find('.upload-file').set(other_file.to_s)
      expect(page).to have_no_css(%(.upload-preview img[src="#{first_preview}"]))
      second_preview = find('.upload-preview img[src^="blob:"]')[:src]

      read_state_of(first_preview, 'first')
      read_state_of(second_preview, 'second')
      expect(page).to have_css('body[data-first="released"][data-second="kept"]')
    end
  end

  context 'when the presign request gets no answer' do
    def other_file = Rails.root.join('tmp/other-logo.png').tap { |path| FileUtils.cp(file, path) }

    # The storage answers the first presign request at once, and the second request only after the example
    def presign_gate = @presign_gate ||= Queue.new.push(:answer)

    let(:presigning_storage) do
      gate = presign_gate
      super().tap do |storage|
        storage.define_singleton_method(:presign) do |id, **options|
          gate.pop
          super(id, **options)
        end
      end
    end

    after do
      presign_gate.close
      other_file.delete
    end

    it 'stops the request after the time limit, shows the error and keeps the form usable' do
      expect(page).to have_css('.upload-preview img[src^="blob:"]')
      page.execute_script("document.querySelector('.upload-file').dataset.stallSeconds = '2'")
      find('.upload-file').set(other_file.to_s)

      message = 'The presign request stopped after 2 seconds with no answer'
      expect(page).to have_css('.upload-error', text: message, wait: 10)
      expect(page).to have_button('Update Feed', disabled: false)
      expect(page).to have_field(type: 'file', disabled: false)
    end
  end

  context 'when the user chooses a file before the script starts' do
    # The script of the application starts after the browser has read the page. This script runs while the browser
    # reads the page. It puts a file in the field, as a user does who chooses a file at once.
    def early_choice
      <<~HTML
        <script>
          {
            const chosen = new DataTransfer()
            chosen.items.add(new File(['GIF89a'], 'early.gif', { type: 'image/gif' }))
            document.querySelector('.upload-file').files = chosen.files
          }
        </script>
      HTML
    end

    # Adds the script above to the end of each page with the form
    def rack_apps
      with_early_choice = lambda do |env|
        status, headers, body = Rails.application.call(env)
        next [status, headers, body] unless headers['content-type'].to_s.start_with?('text/html')

        html = body.enum_for(:each).to_a.join
        body.close if body.respond_to?(:close)
        html.sub!('</body>', "#{early_choice}</body>") if html.include?('upload-file')

        [status, headers.except('content-length'), [html]]
      end

      super.merge('/' => with_early_choice)
    end

    # The page itself chooses the file
    def choose_file = nil

    it 'uploads that file and keeps it in the field' do
      expect(page).to have_field(class: 'upload-data', type: :hidden, with: /"filename":"early.gif"/)
      expect(find('.upload-file').value).to end_with('early.gif')
      expect(page).to have_no_css('.upload-error')
    end
  end

  context 'when the presign request fails' do
    def rack_apps = super.merge('/s3/params' => ->(_env) { [503, {}, []] })

    it 'shows the error and keeps the form usable' do
      expect(page).to have_css('.upload-error', text: 'The presign request failed (503)')
      expect(page).to have_button('Update Feed', disabled: false)
    end
  end

  context 'when the presign request fails on the network' do
    # The server closes the connection and sends no answer
    def rack_apps = super.merge('/s3/params' => ->(env) { [200, {}, [env['rack.hijack'].call.close.to_s]] })

    it 'shows a general error, and not the text of the browser, and keeps the form usable' do
      expect(page).to have_css('.upload-error', exact_text: 'The presign request failed')
      expect(page).to have_button('Update Feed', disabled: false)
    end
  end

  context 'when the answer of the presign request is not JSON' do
    def rack_apps = super.merge('/s3/params' => ->(_env) { [200, { 'content-type' => 'text/html' }, ['<html>']] })

    it 'shows a general error, and not the text of the browser, and keeps the form usable' do
      expect(page).to have_css('.upload-error', exact_text: 'The presign request failed')
      expect(page).to have_button('Update Feed', disabled: false)
    end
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
