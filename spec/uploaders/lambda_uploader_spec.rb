# frozen_string_literal: true

require 'rails_helper'

RSpec.describe LambdaUploader do
  describe '#lambda_process_versions' do
    it 'asks the Lambda function for a resized version of a WebP logo' do
      file = described_class.uploaded_file(
        'id' => 'logo.webp', 'storage' => 'cache', 'metadata' => { 'mime_type' => 'image/webp' }
      )
      assembly = described_class.new(:store).lambda_process_versions(file, name: :logo)

      expect(assembly[:versions]).to contain_exactly(include(width: 270, height: 180))
    end
  end
end
