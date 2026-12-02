# frozen_string_literal: true

DiscourseCollapseReply::Engine.routes.draw do
  put "/posts/:post_id" => "collapses#update"
  delete "/posts/:post_id" => "collapses#destroy"
end

Discourse::Application.routes.draw { mount DiscourseCollapseReply::Engine, at: "collapse-reply" }
