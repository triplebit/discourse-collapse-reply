# frozen_string_literal: true

RSpec.describe DiscourseCollapseReply::Patches do
  it "patches only core methods that still exist" do
    missing =
      described_class.targets.flat_map do |target, patch|
        DiscourseCollapseReply.missing_methods(target, patch).map { |name| "#{target}##{name}" }
      end

    expect(missing).to be_empty
  end

  it "reports a patched method that core no longer defines" do
    patch = Module.new { def no_such_core_method = nil }

    expect(DiscourseCollapseReply.missing_methods(::TopicView, patch)).to eq([:no_such_core_method])
  end
end
