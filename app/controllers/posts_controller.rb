# frozen_string_literal: true

class PostsController < ApplicationController
  include Pagy::Method

  # GET /posts
  # GET /feeds/:feed_id/posts
  def index
    Feed.find(params.expect(:feed_id)) if params[:feed_id] # Rails answers 404 for a feed that does not exist
    result = PostsAggregator.run(params)

    if result.respond_to?(:errors) # no feed gave a post
      flash.now[:alert] = result.errors.messages[:exception]
      @posts = []
    else
      @pagy, @posts = pagy(:offset, result)
    end
  end
end
