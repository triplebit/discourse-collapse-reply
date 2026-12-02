# discourse-collapse-reply

Staff (admins and moderators) can collapse a reply the way GitHub hides issue comments, with one reason: spam, abuse, off-topic, outdated, duplicate or resolved. The reply stays in the topic as a short bar ("This reply was collapsed as off-topic."). Logged-in users can expand it in place. Logged-out visitors and crawlers see only the bar. The server withholds the content from them on every route, including JSON, raw, revisions, RSS, crawler HTML, print, search, user activity, embeds and oneboxes. Staff can uncollapse a reply. Collapsing and uncollapsing are recorded in the staff action log.

The site setting `collapse_reply_enabled` (default on) turns the feature off. When it is off, collapsed replies show normally again.

## Installation

Add the plugin to `app.yml`, then rebuild:

```yml
hooks:
  after_code:
    - exec:
        cd: $home/plugins
        cmd:
          - git clone <URL of your copy of this repository>
```

```sh
cd /var/discourse && ./launcher rebuild app
```

## API

- `PUT /collapse-reply/posts/:post_id` with `reason` (one of `spam abuse off_topic outdated duplicate resolved`)
- `DELETE /collapse-reply/posts/:post_id`

Both are staff only, and neither works on the first post of a topic.

## Known limits

- A reply's text is still visible to anonymous visitors where it was already copied before the reply was collapsed: quotes of it in other posts, oneboxes already baked into other posts, uploads opened by direct URL, emails, webhooks, and AI summaries or embeddings made from it.
- Pages and feeds that were cached before collapsing can keep the old content for a short time: anonymous page and CDN caches for about 1 minute, and a user's summary links for up to 1 hour.
- An anonymous visitor who already has the topic open keeps the content until they reload the page.
- Logged-in users see collapsed replies in full everywhere, including search. The one exception: a link to a collapsed reply never expands into a onebox, for anyone.
- If a collapsed reply is split into a new topic and becomes its first post, the collapse is removed.
- The bar replaces the `post-content-cooked-html` outlet, which the bundled blog plugin also replaces; with both enabled only one of the two renders.
- The plugin changes core internals. On boot it logs a warning if one of the core methods it changes no longer exists, and `spec/lib/patches_spec.rb` fails in that case.
