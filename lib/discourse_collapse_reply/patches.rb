# frozen_string_literal: true

# Keep collapsed replies away from anonymous viewers. The topic stream keeps the
# post with a placeholder; every other route either drops it or 404s.
module DiscourseCollapseReply
  module Patches
    def self.targets
      {
        ::Guardian => GuardianPatch,
        ::BasicPostSerializer => BasicPostSerializerPatch,
        ::TopicView => TopicViewPatch,
        ::LatestPostsQuery => LatestPostsQueryPatch,
        ::Search => SearchPatch,
        ::UserSummary => UserSummaryPatch,
        ::EmbedHelper => EmbedHelperPatch,
        ::UserAction.singleton_class => UserActionClassPatch,
        ::TopicLink.singleton_class => TopicLinkClassPatch,
        ::Oneboxer.singleton_class => OneboxerClassPatch,
        ::ReviewableFlaggedPost => ReviewableFlaggedPostPatch,
      }.tap do |targets|
        # Bundled plugin, may be absent.
        if (solved = "DiscourseSolved::BuildSchemaMarkup".safe_constantize)
          targets[solved] = SolvedSchemaPatch
        end
      end
    end

    # Offers "Collapse post" first among the review queue's ways to agree with a flag.
    module ReviewableFlaggedPostPatch
      def build_combined_actions(actions, guardian, args)
        super
        bundle = actions.bundles.find { |b| b.id == "#{id}-agree" }
        return if bundle.nil? || !collapse_reply_offered?(guardian)

        build_action(
          actions,
          :agree_and_collapse,
          icon: "compress",
          bundle:,
          translation_prefix: "discourse_collapse_reply.reviewable.agree_and_collapse",
        )
        bundle.actions.unshift(bundle.actions.pop)
      end
    end

    # The topic stream never calls can_see_post?, so the placeholder stays there
    # while /posts/:id, /raw, revisions, user feeds and Post.secured drop the post.
    module GuardianPatch
      def can_see_post?(post)
        super && !DiscourseCollapseReply.hide?(self, post)
      end

      def can_view_edit_history?(post)
        super && !DiscourseCollapseReply.hide?(self, post)
      end

      def filter_hidden_posts(...)
        DiscourseCollapseReply.exclude_for(self, super)
      end

      private

      def visible_post_state_sql
        sql = super
        return sql if !DiscourseCollapseReply.hidden_for?(self)
        "#{sql} AND #{DiscourseCollapseReply.not_collapsed_sql}"
      end
    end

    # Covers PostSerializer and its subclasses, search, wordpress and the .md endpoint.
    module BasicPostSerializerPatch
      CONTENT_KEYS = %i[
        raw
        excerpt
        blurb
        edit_reason
        link_counts
        mentioned_users
        localized_oneboxes
        polls
        polls_votes
        event
        event_oneboxes
        event_onebox_occurrences
      ].freeze

      def cooked
        return super if !DiscourseCollapseReply.hide?(scope, object)
        DiscourseCollapseReply.placeholder(object)
      end

      def attributes
        hash = super
        return hash if !DiscourseCollapseReply.hidden_for?(scope)
        hash = hash.except(*CONTENT_KEYS) if DiscourseCollapseReply.collapsed?(object)

        # discourse-events puts excerpts of replies on the first post's calendar.
        if hash[:calendar_details].present?
          collapsed =
            PostCustomField
              .joins(:post)
              .where(name: DiscourseCollapseReply::FIELD, posts: { topic_id: object.topic_id })
              .pluck("posts.post_number")
          hash[:calendar_details] = hash[:calendar_details].reject do |entry|
            collapsed.include?(entry[:post_number])
          end
        end
        hash
      end
    end

    module TopicViewPatch
      # Crawler HTML and print. Not done with the topic_crawler_skip_post modifier
      # because discourse-solved's modifier ignores the incoming value and would clobber ours.
      def crawler_posts
        posts = super
        return posts if !DiscourseCollapseReply.hidden_for?(guardian)
        posts&.reject { |post| DiscourseCollapseReply.collapsed?(post) }
      end

      # Open Graph / meta description of /t/slug/id/N.
      def summary(...)
        DiscourseCollapseReply.hide?(guardian, desired_post) ? nil : super
      end

      def image_url
        DiscourseCollapseReply.hide?(guardian, desired_post) ? nil : super
      end

      def image_upload
        DiscourseCollapseReply.hide?(guardian, desired_post) ? nil : super
      end

      # Topic RSS.
      def recent_posts
        posts = super
        return posts if !DiscourseCollapseReply.hidden_for?(guardian)
        DiscourseCollapseReply.reject_collapsed(posts)
      end
    end

    # /posts.json and /posts.rss.
    module LatestPostsQueryPatch
      def public_posts(...)
        DiscourseCollapseReply.exclude_for(guardian, super)
      end
    end

    # Single choke point for full-text and exact-phrase (raw ILIKE) post search.
    module SearchPatch
      private

      def posts_query(...)
        DiscourseCollapseReply.exclude_for(@guardian, super)
      end
    end

    module UserSummaryPatch
      def links
        DiscourseCollapseReply.exclude_for(@guardian, super)
      end
    end

    # /embed/comments.
    module EmbedHelperPatch
      def get_html(post)
        return super if !DiscourseCollapseReply.hide?(guardian, post)
        raw DiscourseCollapseReply.placeholder(post)
      end
    end

    # /user_actions.json (user activity). Its SQL aliases the target post as "p".
    module UserActionClassPatch
      def apply_common_filters(builder, user_id, guardian, *)
        result = super
        if DiscourseCollapseReply.hidden_for?(guardian)
          builder.where(DiscourseCollapseReply.not_collapsed_sql("p"))
        end
        result
      end
    end

    # Links list in the topic map.
    module TopicLinkClassPatch
      private

      def apply_source_post_visibility_filters(builder, guardian, source_post:)
        super
        if DiscourseCollapseReply.hidden_for?(guardian)
          builder.where(DiscourseCollapseReply.not_collapsed_sql(source_post))
        end
      end
    end

    # discourse-solved prints every reply's full text as QAPage JSON-LD in the page head.
    module SolvedSchemaPatch
      private

      def fetch_suggested_answers(params:, topic:, accepted_answers:)
        posts = super
        SiteSetting.collapse_reply_enabled ? DiscourseCollapseReply.reject_collapsed(posts) : posts
      end
    end

    # The excerpt is baked into the linking post's public HTML, so refuse it for everyone.
    module OneboxerClassPatch
      def local_topic_html(url, route, opts)
        post_number = route[:post_number].to_i
        collapsed =
          SiteSetting.collapse_reply_enabled && post_number > 1 &&
            PostCustomField
              .joins(:post)
              .where(
                name: DiscourseCollapseReply::FIELD,
                posts: {
                  topic_id: (route[:id] || route[:topic_id]).to_i,
                  post_number:,
                },
              )
              .exists?
        collapsed ? nil : super
      end
    end
  end
end
