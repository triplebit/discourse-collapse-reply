# frozen_string_literal: true

class DiscourseCollapseReply::CollapsesController < ::ApplicationController
  requires_plugin DiscourseCollapseReply::PLUGIN_NAME

  before_action :ensure_logged_in
  before_action :ensure_staff
  before_action :find_post

  def update
    reason = params.require(:reason)
    if DiscourseCollapseReply::REASONS.exclude?(reason)
      raise Discourse::InvalidParameters.new(:reason)
    end

    @post.upsert_custom_fields(DiscourseCollapseReply::FIELD => reason)
    log_staff_action("collapse_reply", reason)
    @post.publish_change_to_clients!(:revised)
    render json: success_json
  end

  def destroy
    reason = DiscourseCollapseReply.reason(@post)
    PostCustomField.where(post_id: @post.id, name: DiscourseCollapseReply::FIELD).delete_all
    log_staff_action("uncollapse_reply", reason)
    @post.publish_change_to_clients!(:revised)
    render json: success_json
  end

  private

  def find_post
    @post = Post.find_by(id: params[:post_id])
    raise Discourse::NotFound if !guardian.can_see?(@post)
    raise Discourse::InvalidParameters.new(:post_id) if @post.is_first_post?
    guardian.ensure_can_collapse_post!(@post)
  end

  def log_staff_action(type, reason)
    StaffActionLogger.new(current_user).log_custom(
      type,
      post_id: @post.id,
      topic_id: @post.topic_id,
      reason: reason,
    )
  end
end
