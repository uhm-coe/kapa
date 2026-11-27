require 'test_helper'

# Contents are edited only: there are no new, create or destroy routes.
class Kapa::ContentsControllerTest < ActionDispatch::IntegrationTest
  setup do
    log_in_as_admin
    @content = Kapa::Content.find_by!(title: "Sample Letter")
  end

  test "show" do
    get kapa_content_path(@content)
    assert_response :success
    assert_includes response.body, "Sample Letter"
  end

  test "update" do
    patch kapa_content_path(@content), params: { content: { body: "<p>New body</p>" }, content_ext: { note: "v2" } }
    assert_redirected_to kapa_content_path(id: @content)
    assert_equal "Template was successfully updated.", flash[:notice]
    @content.reload
    assert_equal "<p>New body</p>", @content.body
    assert_equal "v2", @content.ext.note
  end

  test "export returns the contents as a fixture file" do
    get export_kapa_contents_path
    assert_response :success
    assert_includes response.body, "Sample Letter"
  end
end
