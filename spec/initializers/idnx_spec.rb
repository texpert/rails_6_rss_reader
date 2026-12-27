# frozen_string_literal: true

require 'rails_helper'
require 'open3'

RSpec.describe Idnx do
  # On a computer with no libidn2, idnx cannot load the library
  let(:no_libidn2) { 'require "ffi"; FFI::Library.prepend(Module.new { def ffi_lib(*) = raise(LoadError) })' }

  # Loads idnx and the initializer in a new Ruby process, which prints the encoded domain.
  # The process can run a script first, and gets the given environment variables.
  def encode(domain, first: '', env: {})
    script = "#{first}; require 'idnx'; load ARGV[0]; print Idnx.to_punycode(ARGV[1].dup.force_encoding('UTF-8'))"
    initializer = Rails.root.join('config/initializers/idnx.rb').to_s

    Open3.capture2e(env, RbConfig.ruby, '-e', script, initializer, domain)
  end

  it 'encodes a domain with a letter that is not ASCII when the locale of the process is not UTF-8' do
    # A process gets its locale when it starts
    output, status = encode('bücher.de', env: { 'LC_ALL' => 'C' })

    expect(status).to be_success, output
    expect(output).to eq('xn--bcher-kva.de')
  end

  it 'loads on a computer with no libidn2, where idnx encodes the domain with its own Ruby code' do
    output, status = encode('bücher.de', first: no_libidn2)

    expect(status).to be_success, output
    expect(output).to eq('xn--bcher-kva.de')
  end

  it 'encodes a domain with capital letters as libidn2 does, on a computer with no libidn2' do
    output, status = encode('BÜCHER.de', first: no_libidn2)

    expect(status).to be_success, output
    expect(output).to eq('xn--bcher-kva.de')
  end

  it 'encodes a domain with capital letters with libidn2' do
    output, status = encode('BÜCHER.de')

    expect(status).to be_success, output
    expect(output).to eq('xn--bcher-kva.de')
  end
end
