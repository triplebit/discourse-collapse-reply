# frozen_string_literal: true

describe "Collapse reply" do
  fab!(:moderator)
  fab!(:user)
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

  it "lets a regular user expand a collapsed reply" do
    collapse_reply!
    sign_in(user)
    topic_page.visit_topic(topic)

    topic_page.within_post(reply) do
      expect(page).to have_css(bar, text: "This reply was collapsed as off-topic.")
      expect(page).to have_no_content("Secret reply content")
      expect(page).to have_no_css(".post__menu-area")
      find("#{bar}__toggle").click
      expect(page).to have_content("Secret reply content")
      expect(page).to have_css(".post__menu-area")
      find("#{bar}__toggle").click
      expect(page).to have_no_content("Secret reply content")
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
