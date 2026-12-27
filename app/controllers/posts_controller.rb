# frozen_string_literal: true

class PostsController < ApplicationController
  include Pagy::Method

  # GET /posts
  def index
    result = PostsAggregator.run(params)

    if result.respond_to?(:errors) # no feed gave a post
      flash.now[:alert] = result.errors.messages[:exception]
      @posts = []
    else
      @pagy, @posts = pagy(:offset, result)
    end
  end
end
