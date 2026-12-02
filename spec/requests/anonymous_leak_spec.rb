# frozen_string_literal: true

RSpec.describe "Collapsed reply content for anonymous visitors" do
  fab!(:author) { Fabricate(:user, trust_level: TrustLevel[1], refresh_auto_groups: true) }
  fab!(:mentioned_user, :user)
  fab!(:user)
  fab!(:group) { Fabricate(:group).tap { |group| group.add(author) } }
  fab!(:first_post) { create_post(user: Fabricate(:user, refresh_auto_groups: true)) }
  fab!(:topic) { first_post.topic }
  fab!(:reply) do
    create_post(
      topic:,
      user: author,
      reply_to_post_number: 1,
      raw:
        "This reply holds #{secret} and links to https://example.com/#{secret} for @#{mentioned_user.username}",
    )
  end
  fab!(:child) { create_post(topic:, reply_to_post_number: reply.post_number) }
  fab!(:embeddable_host)
  fab!(:image, :image_upload)

  # Unique word that only exists in the collapsed reply.
  def secret
    "zebracollapsemarker"
  end

  before do
    SiteSetting.collapse_reply_enabled = true
    SearchIndexer.enable
    SearchIndexer.index(reply, force: true)
    PostRevisor.new(reply).revise!(
      author,
      { raw: "#{reply.raw} (edited)" },
      force_new_version: true,
    )
    TopicLink.where(post_id: reply.id).update_all(clicks: 1)
    UserActionManager.enable
    UserActionManager.post_created(reply)
    reply.update_column(:image_upload_id, image.id)
  end

  def collapse!
    reply.upsert_custom_fields("collapsed_reason" => "off_topic")
  end

  def crawler
    { "HTTP_USER_AGENT" => "Googlebot" }
  end

  def responses
    requests = {
      "topic json" => ["/t/#{topic.id}.json", { params: { include_raw: 1 } }],
      "topic json by number" => ["/t/#{topic.id}/#{reply.post_number}.json"],
      "topic posts json" => [
        "/t/#{topic.id}/posts.json",
        { params: { post_ids: [reply.id], include_raw: 1 } },
      ],
      "post json" => ["/posts/#{reply.id}.json"],
      "post by number" => ["/posts/by_number/#{topic.id}/#{reply.post_number}.json"],
      "cooked" => ["/posts/#{reply.id}/cooked.json"],
      "post raw" => ["/posts/#{reply.id}/raw"],
      "raw by number" => ["/raw/#{topic.id}/#{reply.post_number}"],
      "raw topic" => ["/raw/#{topic.id}"],
      "raw revision" => ["/raw/#{topic.id}/#{reply.post_number}", { params: { revision: 2 } }],
      "revision" => ["/posts/#{reply.id}/revisions/2.json"],
      "latest revision" => ["/posts/#{reply.id}/revisions/latest.json"],
      "replies" => ["/posts/#{first_post.id}/replies.json"],
      "reply history" => ["/posts/#{child.id}/reply-history.json"],
      "excerpts" => ["/t/#{topic.id}/excerpts.json", { params: { post_ids: [reply.id] } }],
      "latest posts json" => ["/posts.json"],
      "latest posts rss" => ["/posts.rss"],
      "topic rss" => ["/t/#{topic.slug}/#{topic.id}.rss"],
      "topic html" => ["/t/#{topic.slug}/#{topic.id}"],
      "crawler topic" => ["/t/#{topic.slug}/#{topic.id}", { headers: crawler }],
      "crawler reply" => [
        "/t/#{topic.slug}/#{topic.id}/#{reply.post_number}",
        { headers: crawler },
      ],
      "print" => ["/t/#{topic.slug}/#{topic.id}/print"],
      "topic markdown" => ["/t/#{topic.slug}/#{topic.id}.md"],
      "reply markdown" => ["/t/#{topic.slug}/#{topic.id}/#{reply.post_number}.md"],
      "search" => ["/search.json", { params: { q: secret } }],
      "exact phrase search" => ["/search.json", { params: { q: "\"#{secret}\"" } }],
      "in-topic search" => ["/search.json", { params: { q: "#{secret} topic:#{topic.id}" } }],
      "header search" => ["/search/query.json", { params: { term: secret } }],
      "user actions" => ["/user_actions.json", { params: { username: author.username } }],
      "user activity rss" => ["/u/#{author.username}/activity.rss"],
      "user summary" => ["/u/#{author.username}/summary.json"],
      "group posts" => ["/groups/#{group.name}/posts.json"],
      "wordpress" => ["/t/#{topic.id}/wordpress.json", { params: { best: 5 } }],
      "embed" => [
        "/embed/comments",
        { params: { topic_id: topic.id }, headers: { "REFERER" => "http://eviltrout.com/a" } },
      ],
    }

    requests.to_h do |label, (path, options)|
      get path, **(options || {})
      # Search echoes the query term, so only its results count.
      body =
        (
          if path.start_with?("/search")
            response.parsed_body.except("grouped_search_result").to_json
          else
            response.body
          end
        )
      [label, body]
    end
  end

  def onebox
    Oneboxer.preview(reply.full_url, invalidate_oneboxes: true)
  end

  def labels_containing_secret
    responses.select { |_label, body| body.include?(secret) }.keys
  end

  def anonymous_reply_json
    get "/t/#{topic.id}.json"
    response.parsed_body["post_stream"]["posts"].find { |post| post["id"] == reply.id }
  end

  it "exposes the reply on every surface before it is collapsed" do
    expect(labels_containing_secret).to match_array(responses.keys)
    expect(onebox).to include(secret)

    get "/t/#{topic.slug}/#{topic.id}/#{reply.post_number}", headers: crawler
    expect(response.body).to include(reply.image_url)
  end

  it "keeps a collapsed reply's content off every anonymous surface" do
    collapse!
    # The user summary is cached for an hour; see README residual limits.
    Discourse.cache.clear

    expect(labels_containing_secret).to be_empty
    expect(onebox).not_to include(secret)

    expect(anonymous_reply_json).to include(
      "collapsed_reason" => "off_topic",
      "cooked" => "<p>This reply was collapsed as off-topic. Log in to view it.</p>",
    )
    expect(anonymous_reply_json.keys).not_to include("raw", "mentioned_users", "link_counts")

    get "/t/#{topic.slug}/#{topic.id}/#{reply.post_number}", headers: crawler
    expect(response.status).to eq(200)
    expect(response.body).to include(topic.title)
    expect(response.body).not_to include(reply.image_url)

    get "/search.json", params: { q: "\"#{secret}\"" }
    expect(response.parsed_body["posts"]).to be_empty
  end

  it "still shows a collapsed reply to logged-in users" do
    collapse!
    sign_in(user)

    get "/t/#{topic.id}.json"
    json = response.parsed_body["post_stream"]["posts"].find { |post| post["id"] == reply.id }
    expect(json["collapsed_reason"]).to eq("off_topic")
    expect(json["cooked"]).to include(secret)

    get "/posts/#{reply.id}.json"
    expect(response.parsed_body["cooked"]).to include(secret)

    get "/search.json", params: { q: secret }
    expect(response.parsed_body["posts"].map { |post| post["id"] }).to include(reply.id)
  end

  it "shows content to anonymous visitors again when the plugin is disabled" do
    collapse!
    SiteSetting.collapse_reply_enabled = false

    expect(anonymous_reply_json["cooked"]).to include(secret)
    expect(anonymous_reply_json).not_to have_key("collapsed_reason")

    get "/posts/#{reply.id}.json"
    expect(response.parsed_body["cooked"]).to include(secret)
  end

  it "loads the collapsed state of a topic stream without a query per post" do
    collapse!
    get "/t/#{topic.id}.json"
    query_count = track_sql_queries { get "/t/#{topic.id}.json" }.size

    3.times { create_post(topic:, user: author).upsert_custom_fields("collapsed_reason" => "spam") }
    get "/t/#{topic.id}.json"

    expect(track_sql_queries { get "/t/#{topic.id}.json" }.size).to eq(query_count)
  end

  it "keeps a collapsed reply out of discourse-solved's JSON-LD" do
    SiteSetting.solved_enabled = true
    SiteSetting.allow_solved_on_all_topics = true

    get "/t/#{topic.slug}/#{topic.id}"
    expect(response.body).to include("application/ld+json").and include(secret)

    collapse!
    get "/t/#{topic.slug}/#{topic.id}"
    expect(response.body).not_to include(secret)
  end

  it "keeps a collapsed reply out of the first post's discourse-events calendar" do
    Jobs.run_immediately!
    SiteSetting.discourse_events_enabled = true
    calendar = create_post(raw: "[calendar]\n[/calendar]")
    dated =
      create_post(
        topic: calendar.topic,
        raw: "Holiday #{secret} plans [date=\"#{1.month.from_now.to_date}\" time=\"10:20:00\"]",
      )
    details = -> do
      get "/t/#{calendar.topic_id}.json"
      response.parsed_body.dig("post_stream", "posts", 0, "calendar_details").to_json
    end

    expect(details.call).to include(secret)
    dated.upsert_custom_fields("collapsed_reason" => "off_topic")
    expect(details.call).not_to include(secret)
  end

  it "removes the collapse when a reply is split into a new topic as its first post" do
    collapse!
    moved =
      topic.move_posts(Discourse.system_user, [reply.id], title: "A new topic made from a reply")

    expect(moved.first_post.id).to eq(reply.id)
    expect(DiscourseCollapseReply.collapsed?(moved.first_post)).to eq(false)
  end
end
