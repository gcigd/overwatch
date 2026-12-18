require "rails_helper"

RSpec.describe "publications/_actions", type: :view do
  def render_panel(**locals)
    render(partial: "publications/actions", locals:)
    Nokogiri::HTML5.fragment(rendered).at_css("[data-publication-actions-target=panel]")
  end

  it "offers no inactive controls or separator when no action is connected" do
    panel = render_panel
    expect(panel.text.squish).to eq("No actions available yet.")
    expect(panel.css("a, button, hr")).to be_empty
  end

  it "shows only connected actions" do
    panel = render_panel(copy_action: "sample#copy")
    expect(panel.text.squish).to eq("Copy link")
    expect(panel.at_css("button[type=button]")["data-action"]).to include("sample#copy")
    expect(panel.css("a, hr, [disabled]")).to be_empty
  end

  it "orders the edit link and copy control before a separate, non-submitting delete control" do
    panel = render_panel(edit_path: "/sample/edit", copy_action: "sample#copy", delete_action: "sample#confirm")
    expect(panel.element_children.map(&:name)).to eq(%w[a button hr button])
    expect(panel.css("a, button").map { |item| item.text.squish }).to eq(["Edit", "Copy link", "Delete"])
    expect(panel.at_css("a")["href"]).to eq("/sample/edit")
    delete = panel.at_css("hr + button[type=button]")
    expect(delete["data-action"]).to include("sample#confirm")
    expect(delete["class"]).to include("text-red-")
  end
end
