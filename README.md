# discourse-collapse-reply

Staff (admins and moderators) can collapse a reply the way GitHub hides issue comments, with one reason: spam, abuse, off-topic, outdated, duplicate or resolved.

> [!NOTE]
> Triplebit Corporation is a 501(c)(3) nonprofit organization, which occasionally develops software used to further our [mission](https://www.triplebit.org/) to defend digital and civil liberties, educate the public on data and financial privacy, and promote free, uncensored internet access.
> 
> This plugin was developed for the [Privacy Guides forum](https://discuss.privacyguides.net/), a 501(c)(3) nonprofit we have determined is aligned with our mission, as well as the [Triplebit forum](https://forum.triplebit.org/).
> 
> ❤️ [If you would like to support our work, please consider making a donation today!](https://www.triplebit.org/donate/)

The reply stays in the topic as a short bar ("This reply was collapsed as off-topic."). Logged-in users can expand it in place. Logged-out visitors and crawlers see only the bar. The server withholds the content from them on every route, including JSON, raw, revisions, RSS, crawler HTML, print, search, user activity, embeds and oneboxes. Staff can uncollapse a reply. Collapsing and uncollapsing are recorded in the staff action log.

In the review queue, "Collapse post" is the first way to agree with a spam, inappropriate or off-topic flag on a reply. It collapses the reply with the matching reason (spam, abuse or off-topic), and unhides it if the flag had hidden it. Other flag types don't offer it; collapse those from the post's admin menu. Staff also get "Collapse Post" in the flag dialog's "Take Action" menu for the same three flag types; there it collapses the reply without adding a flag of its own.

However staff collapse a reply, any pending flags on it are agreed with, so it doesn't stay in the review queue.

The site setting `collapse_reply_enabled` (default on) turns the feature off. When it is off, collapsed replies show normally again.

## Installation

Add the plugin to `app.yml`, then rebuild:

```yml
hooks:
  after_code:
    - exec:
        cd: $home/plugins
        cmd:
          - git clone https://github.com/triplebit/discourse-collapse-reply.git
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
