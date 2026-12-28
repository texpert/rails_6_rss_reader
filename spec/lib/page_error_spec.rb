# frozen_string_literal: true

require 'rails_helper'

RSpec.describe PageError do
  describe '.text' do
    it 'gives only the general message outside development' do
      expect(described_class.text('The feed is not saved.', 'RuntimeError: the cause')).to eq('The feed is not saved.')
    end

    it 'adds the cause in development, so the developer sees it on the page' do
      allow(Rails.env).to receive(:development?).and_return(true)

      expect(described_class.text('The feed is not saved.', 'RuntimeError: the cause'))
        .to eq('The feed is not saved. (RuntimeError: the cause)')
    end

    it 'shortens a long cause, because a flash message must fit in the session cookie' do
      allow(Rails.env).to receive(:development?).and_return(true)

      expect(described_class.text('General.', 'x' * 1000).length).to eq('General. ()'.length + 300)
    end
  end
end
