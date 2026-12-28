# frozen_string_literal: true

module PostsHelper
  # A feed gives the address of each post, and a visitor can add any feed.
  # So only an http or https address becomes a link, and not a `javascript:` address, for example.
  def post_link(post)
    url = post.url.to_s.strip
    return post.title unless url.match?(%r{\Ahttps?://}i)

    link_to post.title, url, target: '_blank', rel: 'noopener'
  end
end
