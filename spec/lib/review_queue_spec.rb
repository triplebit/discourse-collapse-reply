# frozen_string_literal: true

RSpec.describe "Collapsing from the review queue" do
  fab!(:moderator)
  fab!(:flagger) { Fabricate(:user, refresh_auto_groups: true) }
  fab!(:topic)
  fab!(:first_post) { Fabricate(:post, topic:) }
  fab!(:reply) { Fabricate(:post, topic:) }

  before { SiteSetting.collapse_reply_enabled = true }

  def reviewable_for(post, flag)
    PostActionCreator.new(flagger, post, PostActionType.types[flag]).perform.reviewable
  end

  def agree_actions(reviewable)
    bundle = reviewable.actions_for(Guardian.new(moderator)).bundles.find { |b| b.id.end_with?("-agree") }
    bundle.actions.map(&:server_action)
  end

  it "offers collapse first when agreeing with a flag on a reply" do
    expect(agree_actions(reviewable_for(reply, :off_topic)).first).to eq("agree_and_collapse")
  end

  it "does not offer it on first posts, unmapped flag types or collapsed replies" do
    expect(agree_actions(reviewable_for(first_post, :off_topic))).not_to include(
      "agree_and_collapse",
    )

    other = Fabricate(:post, topic:)
    reviewable =
      PostActionCreator.notify_moderators(flagger, other, "please look at this").reviewable
    expect(agree_actions(reviewable)).not_to include("agree_and_collapse")

    reviewable = reviewable_for(reply, :spam)
    DiscourseCollapseReply.collapse!(reply, "spam", moderator)
    expect(agree_actions(reviewable.reload)).not_to include("agree_and_collapse")
  end

  it "collapses with the flag's reason, unhides the post and agrees with the flag" do
    reviewable = reviewable_for(reply, :inappropriate)
    reply.hide!(PostActionType.types[:inappropriate])

    result = reviewable.perform(moderator, :agree_and_collapse)

    expect(result).to be_success
    expect(reviewable.reload).to be_approved
    expect(reply.reload.hidden).to eq(false)
    expect(reply.custom_fields["collapsed_reason"]).to eq("abuse")
    expect(UserHistory.where(custom_type: "collapse_reply", post_id: reply.id)).to exist
  end
end
