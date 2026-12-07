import { action } from "@ember/object";
import { ajax } from "discourse/lib/ajax";
import { popupAjaxError } from "discourse/lib/ajax-error";
import { apiInitializer } from "discourse/lib/api";
import boundAvatarTemplate from "discourse/ui-kit/helpers/d-bound-avatar-template";
import { i18n } from "discourse-i18n";
import CollapsedReply from "../components/collapsed-reply.gjs";
import CollapseReplyModal from "../components/modal/collapse-reply-modal.gjs";

const CollapsedReplyContent = <template>
  {{#if @outletArgs.post.collapsed_reason}}
    {{#if @outletArgs.post.collapse_reply_expanded}}
      {{yield}}
    {{/if}}
  {{else}}
    {{yield}}
  {{/if}}
</template>;

// Collapsed replies hide the avatar column, so a small one sits by the name inside the box.
const CollapsedReplyAvatar = <template>
  {{#if @outletArgs.post.collapsed_reason}}
    <span class="collapsed-reply__avatar">
      {{boundAvatarTemplate @outletArgs.post.avatar_template "tiny"}}
    </span>
  {{/if}}
</template>;

export default apiInitializer((api) => {
  if (!api.container.lookup("service:site-settings").collapse_reply_enabled) {
    return;
  }

  const modal = api.container.lookup("service:modal");

  api.addTrackedPostProperties(
    "collapsed_reason",
    "can_collapse",
    "collapse_reply_expanded"
  );
  api.renderBeforeWrapperOutlet("post-metadata", CollapsedReply);
  api.renderBeforeWrapperOutlet(
    "post-meta-data-poster-name",
    CollapsedReplyAvatar
  );
  // Content is only rendered on demand; anonymous users never get it.
  api.renderInOutlet("post-content-cooked-html", CollapsedReplyContent);

  // Outside staff, a collapsed reply only offers flag, edit and delete, shown
  // directly rather than behind "…". Each still renders only for who may use it.
  api.registerValueTransformer(
    "post-menu-buttons",
    ({ value: dag, context: { post, buttonKeys, collapsedButtons } }) => {
      if (!post.collapsed_reason || api.getCurrentUser()?.staff) {
        return;
      }

      const allowed = [buttonKeys.FLAG, buttonKeys.EDIT, buttonKeys.DELETE];
      dag.entries().forEach(([key]) => {
        if (!allowed.includes(key)) {
          dag.delete(key);
        }
      });
      allowed.forEach((key) => collapsedButtons.show(key));
    }
  );

  // Core hardcodes the flag modal's "Take Action" menu and has no hook for it,
  // so this patches the modal: "Collapse Post" goes first when the chosen flag
  // type maps to a collapse reason. It collapses without creating a flag.
  const flagReasons = {
    spam: "spam",
    inappropriate: "abuse",
    off_topic: "off_topic",
  };
  api.modifyClass(
    "component:modal/flag",
    (Superclass) =>
      class extends Superclass {
        get flagActions() {
          const bundle = super.flagActions;
          const post = this.args.model.flagModel;
          if (
            post.can_collapse &&
            !post.collapsed_reason &&
            flagReasons[this.selected?.name_key]
          ) {
            bundle.actions.unshift({
              action_name: "agree_and_collapse",
              icon: "compress",
              label: i18n("collapse_reply.take_action.title"),
              description: i18n("collapse_reply.take_action.details"),
              client_action: "collapse_reply",
            });
          }
          return bundle;
        }

        @action
        async takeAction(actionable) {
          if (actionable.client_action !== "collapse_reply") {
            return super.takeAction(actionable);
          }

          const post = this.args.model.flagModel;
          const reason = flagReasons[this.selected.name_key];
          try {
            await ajax(`/collapse-reply/posts/${post.id}`, {
              type: "PUT",
              data: { reason },
            });
            post.collapsed_reason = reason;
            this.args.closeModal();
          } catch (e) {
            popupAjaxError(e);
          }
        }
      }
  );

  api.addPostAdminMenuButton((post) => {
    if (!post.can_collapse) {
      return;
    }

    if (post.collapsed_reason) {
      return {
        className: "uncollapse-reply",
        icon: "expand",
        label: "collapse_reply.uncollapse",
        action: async () => {
          try {
            await ajax(`/collapse-reply/posts/${post.id}`, { type: "DELETE" });
            post.collapsed_reason = null;
            post.collapse_reply_expanded = false;
          } catch (e) {
            popupAjaxError(e);
          }
        },
      };
    }

    return {
      className: "collapse-reply",
      icon: "compress",
      label: "collapse_reply.collapse",
      action: () => modal.show(CollapseReplyModal, { model: { post } }),
    };
  });
});
