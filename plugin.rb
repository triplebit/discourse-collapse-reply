# frozen_string_literal: true

# name: discourse-collapse-reply
# about: Lets staff collapse a reply behind a reason bar, where only logged-in users can expand it.
# version: 0.1
# authors: Triplebit, Alice Marquez, Jonah Aragon
# url: https://github.com/triplebit/discourse-collapse-reply

enabled_site_setting :collapse_reply_enabled

register_asset "stylesheets/collapse-reply.scss"

register_svg_icon "compress"
register_svg_icon "expand"

module ::DiscourseCollapseReply
  PLUGIN_NAME = "discourse-collapse-reply"
  FIELD = "collapsed_reason"
  REASONS = %w[spam abuse off_topic outdated duplicate resolved].freeze

  def self.hidden_for?(guardian)
    SiteSetting.collapse_reply_enabled && !guardian&.authenticated?
  end

  # Memoized on the post; TopicView preloads it for the whole stream to avoid N+1.
  def self.reason(post)
    return if post.nil?
    if !post.instance_variable_defined?(:@collapse_reply_reason)
      remember(post, PostCustomField.where(post_id: post.id, name: FIELD).pick(:value))
    end
    post.instance_variable_get(:@collapse_reply_reason)
  end

  def self.remember(post, reason)
    post.instance_variable_set(:@collapse_reply_reason, reason)
  end

  def self.collapse!(post, reason, user)
    post.upsert_custom_fields(FIELD => reason)
    StaffActionLogger.new(user).log_custom(
      "collapse_reply",
      post_id: post.id,
      topic_id: post.topic_id,
      reason: reason,
    )
    post.publish_change_to_clients!(:revised)
  end

  def self.collapsed?(post)
    reason(post).present?
  end

  def self.hide?(guardian, post)
    hidden_for?(guardian) && collapsed?(post)
  end

  def self.not_collapsed_sql(posts_table = "posts")
    "NOT EXISTS (SELECT 1 FROM post_custom_fields collapse_reply_pcf WHERE collapse_reply_pcf.post_id = #{posts_table}.id AND collapse_reply_pcf.name = '#{FIELD}')"
  end

  def self.exclude_for(guardian, relation)
    hidden_for?(guardian) ? relation.where(not_collapsed_sql) : relation
  end

  def self.reject_collapsed(posts)
    ids = PostCustomField.where(post_id: posts.map(&:id), name: FIELD).pluck(:post_id).to_set
    posts.reject { |post| ids.include?(post.id) }
  end

  def self.placeholder(post)
    reason = reason(post)
    label = I18n.t("discourse_collapse_reply.reasons.#{reason}", default: reason.to_s)
    "<p>#{ERB::Util.html_escape(I18n.t("discourse_collapse_reply.placeholder", reason: label))}</p>"
  end

  # Methods of `patch` that `target` (or anything else in its ancestry) no longer defines.
  def self.missing_methods(target, patch)
    (patch.instance_methods(false) + patch.private_instance_methods(false)).reject do |name|
      (target.ancestors - [patch]).any? do |mod|
        mod.method_defined?(name, false) || mod.private_method_defined?(name, false)
      end
    end
  end
end

require_relative "lib/discourse_collapse_reply/engine"

after_initialize do
  reloadable_patch do
    DiscourseCollapseReply::Patches.targets.each do |target, patch|
      missing = DiscourseCollapseReply.missing_methods(target, patch)
      if missing.present?
        Rails.logger.warn(
          "[#{DiscourseCollapseReply::PLUGIN_NAME}] #{target} no longer defines #{missing.join(", ")}. " \
            "Collapsed replies may be readable by anonymous users through it; update the plugin.",
        )
      end
      target.prepend(patch)
    end
  end

  add_to_class(:guardian, :can_collapse_post?) do |post|
    is_staff? && post.post_number > 1 && !post.trashed?
  end

  # A flag's type picks the collapse reason; other flag types don't offer the action.
  # shortcut: no reason picker in the review queue, add one if moderators need the other reasons there.
  add_to_class(:reviewable_flagged_post, :collapse_reply_reason) do
    types = PostActionTypeView.new.types
    flagged = reviewable_scores.select(&:pending?).map(&:reviewable_score_type)
    reasons = { spam: "spam", inappropriate: "abuse", off_topic: "off_topic" }
    reasons.find { |flag, _| flagged.include?(types[flag]) }&.last
  end

  add_to_class(:reviewable_flagged_post, :collapse_reply_offered?) do |guardian|
    SiteSetting.collapse_reply_enabled && guardian.can_collapse_post?(post) &&
      !post.user_deleted? && !DiscourseCollapseReply.collapsed?(post) &&
      collapse_reply_reason.present?
  end

  # A hidden post would stay hidden behind its own notice, so collapsing replaces hiding.
  add_to_class(:reviewable_flagged_post, :perform_agree_and_collapse) do |performed_by, args|
    reason = collapse_reply_reason
    post.unhide! if post.hidden?
    DiscourseCollapseReply.collapse!(post, reason, performed_by)
    agree(performed_by, args)
  end

  # A reply split into a new topic becomes its first post, which can't be collapsed or uncollapsed.
  on(:post_moved) do |post|
    if post.post_number == 1
      PostCustomField.where(post_id: post.id, name: DiscourseCollapseReply::FIELD).delete_all
    end
  end

  topic_view_post_custom_fields_allowlister { |_user, _topic| [DiscourseCollapseReply::FIELD] }

  TopicView.on_preload do |topic_view|
    next if !SiteSetting.collapse_reply_enabled || (fields = topic_view.post_custom_fields).nil?
    topic_view.posts.each do |post|
      DiscourseCollapseReply.remember(post, fields.dig(post.id, DiscourseCollapseReply::FIELD))
    end
  end

  add_to_serializer(
    :post,
    :collapsed_reason,
    include_condition: -> { DiscourseCollapseReply.collapsed?(object) },
  ) { DiscourseCollapseReply.reason(object) }

  add_to_serializer(:post, :can_collapse) { scope.can_collapse_post?(object) }
end
