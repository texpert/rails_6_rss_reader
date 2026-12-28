# frozen_string_literal: true

require 'rails_helper'

RSpec.describe 'feeds/new' do
  before do
    assign(:feed, Feed.new(title: 'MyString', url: 'MyString'))
  end

  it 'renders new feed form' do
    render

    assert_select 'form[action=?][method=?]', feeds_path, 'post' do
      assert_select 'input[name=?]', 'feed[url]'
    end
  end

  it 'connects the label of the logo to the file field' do
    render

    assert_select 'label[for=feed_logo]', text: 'Logo'
    assert_select '#feed_logo', count: 1
    assert_select 'input#feed_logo[type=file][accept*="image/png"]'
  end

  # Firefox fills a field again after a page reload, and the hidden field would then keep an earlier upload
  it 'tells the browser not to fill the hidden field of the logo again' do
    render

    assert_select 'input.upload-data[type=hidden][autocomplete=off]'
  end
end
