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

  it 'loads on a computer with no libidn2, where the gem uri-idna encodes the domain' do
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

  it 'changes full-width letters to ASCII letters as libidn2 does, on a computer with no libidn2' do
    output, status = encode('ｅｘａｍｐｌｅ.com', first: no_libidn2)

    expect(status).to be_success, output
    expect(output).to eq('example.com')
  end

  it 'changes full-width letters to ASCII letters with libidn2' do
    output, status = encode('ｅｘａｍｐｌｅ.com')

    expect(status).to be_success, output
    expect(output).to eq('example.com')
  end

  # A zero width joiner between two Latin letters breaks a rule of the first attempt.
  # The transitional rules of the second attempt remove it.
  it 'removes a zero width joiner in a second attempt as libidn2 does, on a computer with no libidn2' do
    output, status = encode("a#{[0x200D].pack('U')}b.de", first: no_libidn2)

    expect(status).to be_success, output
    expect(output).to eq('ab.de')
  end

  it 'removes a zero width joiner in a second attempt with libidn2' do
    output, status = encode("a#{[0x200D].pack('U')}b.de")

    expect(status).to be_success, output
    expect(output).to eq('ab.de')
  end

  it 'refuses a label that ends with a hyphen as libidn2 does, on a computer with no libidn2' do
    output, status = encode('bücher-.de', first: no_libidn2)

    expect(status).not_to be_success
    expect(output).to include('URI::IDNA::Error')
  end

  # Without libidn2, the new process uses the gem uri-idna, which gives another error (the example above)
  it 'refuses a label that ends with a hyphen with libidn2' do
    skip 'This computer has no libidn2' unless defined?(Idnx::LIB)
    output, status = encode('bücher-.de')

    expect(status).not_to be_success
    expect(output).to include('Idnx::Error')
  end
end
