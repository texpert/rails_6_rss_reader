# frozen_string_literal: true

require 'rails_helper'

RSpec.describe 'Destroy link in the feeds list', :js, type: :feature do
  let!(:feed) { create(:feed) }

  before { visit feeds_path }

  it 'deletes the feed when the user confirms' do
    accept_confirm('Are you sure?') { click_link 'Destroy' }

    expect(page).to have_text('Feed was successfully destroyed')
    expect(Feed).not_to exist(feed.id)
  end

  it 'keeps the feed when the user does not confirm' do
    dismiss_confirm('Are you sure?') { click_link 'Destroy' }

    expect(page).to have_link('Destroy')
    expect(Feed).to exist(feed.id)
  end
end
