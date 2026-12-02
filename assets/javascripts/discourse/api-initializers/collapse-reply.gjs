import { ajax } from "discourse/lib/ajax";
import { popupAjaxError } from "discourse/lib/ajax-error";
import { apiInitializer } from "discourse/lib/api";
import CollapsedReply from "../components/collapsed-reply.gjs";
import CollapseReplyModal from "../components/modal/collapse-reply-modal.gjs";

export default apiInitializer((api) => {
  if (!api.container.lookup("service:site-settings").collapse_reply_enabled) {
    return;
  }

  const modal = api.container.lookup("service:modal");

  api.addTrackedPostProperties("collapsed_reason", "can_collapse");
  api.renderInOutlet("post-content-cooked-html", CollapsedReply);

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
