# frozen_string_literal: true

class FeedsController < ApplicationController
  include Pagy::Method

  before_action :set_feed, only: %i[show edit update destroy]

  # GET /feeds
  def index
    @pagy, @feeds = pagy(Feed.order(:title))
  end

  # GET /feeds/1
  def show; end

  # GET /feeds/new
  def new
    @feed = Feed.new
  end

  # GET /feeds/1/edit
  def edit; end

  # POST /feeds
  def create
    @feed = FeedCreator.run(feed_params)

    if @feed.errors.empty?
      redirect_to @feed, notice: I18n.t('feeds.create_success')
    else
      render :new, status: :unprocessable_content
    end
  end

  # PATCH/PUT /feeds/1
  def update
    if @feed.update(feed_params)
      redirect_to @feed, notice: I18n.t('feeds.update_success')
    else
      render :edit, status: :unprocessable_content
    end
  end

  # DELETE /feeds/1
  def destroy
    @feed.destroy
    redirect_to feeds_url, notice: I18n.t('feeds.destroy_success')
  end

  private

  def set_feed
    @feed = Feed.find(params.expect(:id))
  end

  def feed_params
    params.expect(feed: %i[title url logo])
  end
end
