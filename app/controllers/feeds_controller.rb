# frozen_string_literal: true

class FeedsController < ApplicationController
  include Pagy::Method

  before_action :set_feed, only: %i[show edit update destroy]

  # In development, Que runs the jobs of the logo at once. An error of the Lambda call, or of the deletion
  # of the earlier logo, then arrives here. The log has the detail of the error (Uploader::Attacher#finalize).
  rescue_from Uploader::PromoteError do |error|
    redirect_to edit_feed_path(error.record), alert: PageError.text(t('feeds.logo_error'), error.message)
  end

  # GET /feeds
  def index
    @pagy, @feeds = pagy(Feed.by_title)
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

  # The title is read-only: FeedCreator takes it from the fetched feed
  def feed_params
    params.expect(feed: %i[url logo])
  end
end
