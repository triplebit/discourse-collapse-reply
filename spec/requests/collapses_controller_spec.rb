# frozen_string_literal: true

RSpec.describe DiscourseCollapseReply::CollapsesController do
  fab!(:user)
  fab!(:moderator)
  fab!(:admin)
  fab!(:topic)
  fab!(:first_post) { Fabricate(:post, topic:) }
  fab!(:reply) { Fabricate(:post, topic:) }

  before { SiteSetting.collapse_reply_enabled = true }

  def collapsed_reason
    PostCustomField.find_by(post_id: reply.id, name: "collapsed_reason")&.value
  end

  describe "#update" do
    it "forbids anonymous users and regular users" do
      put "/collapse-reply/posts/#{reply.id}.json", params: { reason: "spam" }
      expect(response.status).to eq(403)

      sign_in(user)
      put "/collapse-reply/posts/#{reply.id}.json", params: { reason: "spam" }
      expect(response.status).to eq(403)
      expect(collapsed_reason).to be_nil
    end

    it "agrees with the reply's pending flags" do
      flagger = Fabricate(:user, refresh_auto_groups: true)
      reviewable = PostActionCreator.off_topic(flagger, reply).reviewable

      sign_in(moderator)
      put "/collapse-reply/posts/#{reply.id}.json", params: { reason: "duplicate" }

      expect(response.status).to eq(200)
      expect(collapsed_reason).to eq("duplicate")
      expect(reviewable.reload).to be_approved
      expect(PostAction.find_by(post: reply, user: flagger).agreed_at).to be_present
    end

    it "lets a moderator collapse a reply, logs it and notifies open topic pages" do
      sign_in(moderator)

      messages =
        MessageBus.track_publish("/topic/#{topic.id}") do
          put "/collapse-reply/posts/#{reply.id}.json", params: { reason: "off_topic" }
        end

      expect(response.status).to eq(200)
      expect(collapsed_reason).to eq("off_topic")
      expect(messages.map { |message| message.data[:type] }).to include(:revised)
      expect(messages.map(&:data).to_s).not_to include(reply.raw)

      log = UserHistory.find_by(custom_type: "collapse_reply")
      expect(log).to have_attributes(
        acting_user_id: moderator.id,
        post_id: reply.id,
        topic_id: topic.id,
        details: "reason: off_topic",
      )
    end

    it "lets an admin change the reason" do
      sign_in(admin)
      put "/collapse-reply/posts/#{reply.id}.json", params: { reason: "spam" }
      put "/collapse-reply/posts/#{reply.id}.json", params: { reason: "resolved" }

      expect(response.status).to eq(200)
      expect(collapsed_reason).to eq("resolved")
    end

    it "rejects an unknown or missing reason" do
      sign_in(admin)

      put "/collapse-reply/posts/#{reply.id}.json", params: { reason: "boring" }
      expect(response.status).to eq(400)

      put "/collapse-reply/posts/#{reply.id}.json"
      expect(response.status).to eq(400)
      expect(collapsed_reason).to be_nil
    end

    it "rejects the first post and returns 404 for an unknown post" do
      sign_in(admin)

      put "/collapse-reply/posts/#{first_post.id}.json", params: { reason: "spam" }
      expect(response.status).to eq(400)

      put "/collapse-reply/posts/#{reply.id + 1000}.json", params: { reason: "spam" }
      expect(response.status).to eq(404)
    end

    it "returns 404 when the plugin is disabled" do
      SiteSetting.collapse_reply_enabled = false
      sign_in(admin)

      put "/collapse-reply/posts/#{reply.id}.json", params: { reason: "spam" }

      expect(response.status).to eq(404)
      expect(collapsed_reason).to be_nil
    end
  end

  describe "#destroy" do
    before { reply.upsert_custom_fields("collapsed_reason" => "spam") }

    it "forbids regular users" do
      sign_in(user)
      delete "/collapse-reply/posts/#{reply.id}.json"

      expect(response.status).to eq(403)
      expect(collapsed_reason).to eq("spam")
    end

    it "lets staff uncollapse a reply and logs it" do
      sign_in(moderator)
      delete "/collapse-reply/posts/#{reply.id}.json"

      expect(response.status).to eq(200)
      expect(collapsed_reason).to be_nil
      expect(UserHistory.find_by(custom_type: "uncollapse_reply")).to have_attributes(
        acting_user_id: moderator.id,
        post_id: reply.id,
        details: "reason: spam",
      )
    end
  end

  describe "post serializer" do
    it "exposes can_collapse to staff on replies only" do
      sign_in(moderator)
      get "/t/#{topic.id}.json"
      posts = response.parsed_body["post_stream"]["posts"]

      expect(posts.map { |post| [post["id"], post["can_collapse"]] }).to contain_exactly(
        [first_post.id, false],
        [reply.id, true],
      )

      sign_in(user)
      get "/t/#{topic.id}.json"
      expect(
        response.parsed_body["post_stream"]["posts"].map { |post| post["can_collapse"] },
      ).to all(eq(false))
    end
  end
end
