# frozen_string_literal: true

module DiscourseCollapseReply
  class Engine < ::Rails::Engine
    engine_name PLUGIN_NAME
    isolate_namespace DiscourseCollapseReply
    config.autoload_paths << File.join(config.root, "lib")
  end
end
