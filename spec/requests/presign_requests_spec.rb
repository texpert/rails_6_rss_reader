# frozen_string_literal: true

require 'rails_helper'

RSpec.describe 'Presign of a direct upload' do
  # The file-system storage of the test environment gives no presign.
  # This storage answers with the options that it gets.
  let(:presigning_storage) do
    Class.new(Shrine::Storage::FileSystem) do
      def presign(_id, **options) = { fields: options }
    end.new('public', prefix: 'uploads/cache')
  end

  around do |example|
    cache_storage = Shrine.storages[:cache]
    Shrine.storages[:cache] = presigning_storage
    example.run
  ensure
    Shrine.storages[:cache] = cache_storage
  end

  it 'encodes the file name in the content disposition' do
    get '/s3/params', params: { filename: 'my "é".png' }

    expect(response.parsed_body['fields']).to include(
      'content_disposition' => %q(attachment; filename="my %22%3F%22.png"; filename*=UTF-8''my%20%22%C3%A9%22.png),
      'content_type'        => 'image/png'
    )
  end
end
