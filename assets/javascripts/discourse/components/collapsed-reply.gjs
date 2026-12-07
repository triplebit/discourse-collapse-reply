import Component from "@glimmer/component";
import { action } from "@ember/object";
import { schedule } from "@ember/runloop";
import { service } from "@ember/service";
import routeAction from "discourse/helpers/route-action";
import DButton from "discourse/ui-kit/d-button";
import icon from "discourse/ui-kit/helpers/d-icon";
import { i18n } from "discourse-i18n";

// The bar, rendered above the post's author line so everything it reveals appears below it.
export default class CollapsedReply extends Component {
  @service currentUser;

  get post() {
    return this.args.outletArgs.post;
  }

  get reasonLabel() {
    return i18n(`collapse_reply.reasons.${this.post.collapsed_reason}`);
  }

  @action
  toggle(_param, event) {
    const bar = event.target.closest(".collapsed-reply");
    const top = bar.getBoundingClientRect().top;
    this.post.collapse_reply_expanded = !this.post.collapse_reply_expanded;

    // Browser scroll anchoring can latch onto a post below and push the bar up
    // when the reply appears; keep the bar where the user clicked it.
    schedule("afterRender", () => {
      window.scrollBy(0, bar.getBoundingClientRect().top - top);
    });
  }

  <template>
    {{#if this.post.collapsed_reason}}
      <div
        class="collapsed-reply
          {{if this.post.collapse_reply_expanded 'collapsed-reply--expanded'}}"
      >
        {{icon "compress"}}
        <span class="collapsed-reply__text">
          {{i18n "collapse_reply.bar" reason=this.reasonLabel}}
        </span>
        {{#if this.currentUser}}
          <DButton
            aria-expanded={{if this.post.collapse_reply_expanded "true" "false"}}
            class="btn-flat collapsed-reply__toggle"
            @action={{this.toggle}}
            @forwardEvent={{true}}
            @label={{if
              this.post.collapse_reply_expanded
              "collapse_reply.hide"
              "collapse_reply.show"
            }}
          />
        {{else}}
          <DButton
            class="btn-flat collapsed-reply__login"
            @action={{routeAction "showLogin"}}
            @label="collapse_reply.log_in_to_view"
          />
        {{/if}}
      </div>
    {{/if}}
  </template>
}
