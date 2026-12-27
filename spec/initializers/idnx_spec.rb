# frozen_string_literal: true

require 'rails_helper'
require 'open3'

RSpec.describe Idnx do
  # A process gets its locale when it starts, so a new Ruby process gets the locale "C"
  def encode_in_c_locale(domain)
    script = 'require "idnx"; load ARGV[0]; print Idnx.to_punycode(ARGV[1])'
    initializer = Rails.root.join('config/initializers/idnx.rb').to_s

    Open3.capture2e({ 'LC_ALL' => 'C' }, RbConfig.ruby, '-e', script, initializer, domain)
  end

  it 'encodes a domain with a letter that is not ASCII when the locale of the process is not UTF-8' do
    output, status = encode_in_c_locale('bücher.de')

    expect(status).to be_success, output
    expect(output).to eq('xn--bcher-kva.de')
  end
end
