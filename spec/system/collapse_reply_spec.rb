# frozen_string_literal: true

describe "Collapse reply" do
  fab!(:moderator)
  fab!(:user, :trust_level_1)
  fab!(:topic)
  fab!(:op) { Fabricate(:post, topic:) }
  fab!(:reply) do
    Fabricate(:post, topic:, raw: "Secret reply content", cooked: "<p>Secret reply content</p>")
  end

  let(:topic_page) { PageObjects::Pages::Topic.new }
  let(:admin_menu) { "[data-content][data-identifier='admin-post-menu']" }
  let(:bar) { ".collapsed-reply" }

  before { SiteSetting.collapse_reply_enabled = true }

  def collapse_reply!
    reply.custom_fields["collapsed_reason"] = "off_topic"
    reply.save_custom_fields
  end

  it "lets a moderator collapse, expand and uncollapse a reply" do
    sign_in(moderator)
    topic_page.visit_topic(topic)
    topic_page.expand_post_actions(reply)
    topic_page.expand_post_admin_actions(reply)
    find("#{admin_menu} .collapse-reply").click
    find(".collapse-reply-modal .btn-primary").click

    topic_page.within_post(reply) do
      expect(page).to have_css(bar, text: "This reply was collapsed as off-topic.")
      expect(page).to have_no_content("Secret reply content")
      find("#{bar}__toggle").click
      expect(page).to have_css("#{bar}__toggle[aria-expanded='true']")
      expect(page).to have_content("Secret reply content")
    end

    topic_page.expand_post_admin_actions(reply)
    find("#{admin_menu} .uncollapse-reply").click
    topic_page.within_post(reply) do
      expect(page).to have_no_css(bar)
      expect(page).to have_content("Secret reply content")
    end
  end

  it "lets a moderator collapse from the flag modal's take action menu" do
    sign_in(moderator)
    topic_page.visit_topic(topic)
    topic_page.expand_post_actions(reply)
    topic_page.within_post(reply) { find(".post-action-menu__flag").click }
    find("#radio_off_topic").click
    find(".flag-modal .reviewable-action-dropdown").click
    find(".select-kit-row", text: "Collapse Post").click

    expect(page).to have_no_css(".flag-modal")
    topic_page.within_post(reply) do
      expect(page).to have_css(bar, text: "This reply was collapsed as off-topic.")
    end
    expect(reply.reload.custom_fields["collapsed_reason"]).to eq("off_topic")
    expect(PostAction.where(post: reply)).to be_empty
  end

  it "lets a regular user read and flag, but not reply to, a collapsed reply" do
    collapse_reply!
    sign_in(user)
    topic_page.visit_topic(topic)

    topic_page.within_post(reply) do
      expect(page).to have_css(bar, text: "This reply was collapsed as off-topic.")
      expect(page).to have_no_content("Secret reply content")
      expect(page).to have_no_css(".post__menu-area")
      expect(page).to have_no_css(".topic-meta-data")
      expect(page).to have_no_css(".topic-avatar .avatar")
      find("#{bar}__toggle").click
      expect(page).to have_content("Secret reply content")
      expect(page).to have_css(".post-action-menu__flag")
      expect(page).to have_no_css(".post-action-menu__reply")
      expect(page).to have_no_css(".post-action-menu__like")
      expect(page).to have_css(".topic-meta-data .collapsed-reply__avatar img")
      expect(page).to have_no_css(".topic-avatar .avatar")
      find("#{bar}__toggle").click
      expect(page).to have_no_content("Secret reply content")
    end
  end

  it "gives the poster only flag, edit and delete once expanded" do
    collapse_reply!
    sign_in(reply.user)
    topic_page.visit_topic(topic)

    topic_page.within_post(reply) do
      expect(page).to have_no_css(".post__menu-area")
      find("#{bar}__toggle").click
      expect(page).to have_css(".post-action-menu__flag")
      expect(page).to have_css(".post-action-menu__edit")
      expect(page).to have_css(".post-action-menu__delete")
      expect(page).to have_no_css(".post-action-menu__reply")
      expect(page).to have_no_css(".post-action-menu__show-more")
      find("#{bar}__toggle").click
      expect(page).to have_no_css(".post__menu-area")
    end
  end

  it "never gives the content to an anonymous visitor" do
    collapse_reply!
    topic_page.visit_topic(topic)

    topic_page.within_post(reply) do
      expect(page).to have_css(bar, text: "This reply was collapsed as off-topic.")
      expect(page).to have_css("#{bar}__login", text: "Log in to view it.")
      expect(page).to have_no_css("#{bar}__toggle")
    end
    expect(page.html).not_to include("Secret reply content")
  end
end
