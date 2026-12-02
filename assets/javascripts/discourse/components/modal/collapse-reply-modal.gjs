import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import { ajax } from "discourse/lib/ajax";
import { popupAjaxError } from "discourse/lib/ajax-error";
import DButton from "discourse/ui-kit/d-button";
import DModal from "discourse/ui-kit/d-modal";
import DModalCancel from "discourse/ui-kit/d-modal-cancel";
import DNativeSelect from "discourse/ui-kit/d-native-select";
import { i18n } from "discourse-i18n";

const REASONS = ["spam", "abuse", "off_topic", "outdated", "duplicate", "resolved"];

export default class CollapseReplyModal extends Component {
  @tracked reason = "off_topic";
  @tracked saving = false;

  reasons = REASONS.map((id) => ({
    id,
    name: i18n(`collapse_reply.reasons.${id}`),
  }));

  @action
  setReason(value) {
    this.reason = value;
  }

  @action
  async collapse() {
    const post = this.args.model.post;
    this.saving = true;
    try {
      await ajax(`/collapse-reply/posts/${post.id}`, {
        type: "PUT",
        data: { reason: this.reason },
      });
      post.collapsed_reason = this.reason;
      this.args.closeModal();
    } catch (e) {
      popupAjaxError(e);
    } finally {
      this.saving = false;
    }
  }

  <template>
    <DModal
      class="collapse-reply-modal"
      @closeModal={{@closeModal}}
      @title={{i18n "collapse_reply.modal.title"}}
    >
      <:body>
        <p>{{i18n "collapse_reply.modal.description"}}</p>
        <label for="collapse-reply-reason">
          {{i18n "collapse_reply.modal.reason"}}
        </label>
        <DNativeSelect
          id="collapse-reply-reason"
          @includeNone={{false}}
          @onChange={{this.setReason}}
          @value={{this.reason}}
          as |select|
        >
          {{#each this.reasons as |r|}}
            <select.Option @value={{r.id}}>{{r.name}}</select.Option>
          {{/each}}
        </DNativeSelect>
      </:body>
      <:footer>
        <DButton
          class="btn-primary"
          @action={{this.collapse}}
          @disabled={{this.saving}}
          @label="collapse_reply.modal.confirm"
        />
        <DModalCancel @close={{@closeModal}} />
      </:footer>
    </DModal>
  </template>
}
