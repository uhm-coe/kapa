require 'test_helper'

class Kapa::TextsControllerTest < ActionDispatch::IntegrationTest
  setup do
    log_in_as_admin
    @person = Kapa::Person.find(1)
    @content = Kapa::Content.find_by!(title: "Sample Letter")
  end

  def create_text
    Kapa::Text.create!(content: @content, person: @person)
  end

  test "create copies the title and body from the content" do
    assert_difference("Kapa::Text.count") do
      post kapa_texts_path, params: { text: { content_id: @content.id, person_id: @person.id }, return_path: kapa_person_path(@person) }
    end
    assert_redirected_to kapa_person_path(@person)
    text = Kapa::Text.last
    assert_equal "Sample Letter", text.title
    assert_equal @content.body, text.body
  end

  test "show" do
    text = create_text
    get kapa_text_path(text)
    assert_response :success
    assert_includes response.body, "Sample Letter"
  end

  test "update" do
    text = create_text
    patch kapa_text_path(text), params: { text: { title: "Edited Letter", body: "<p>Edited</p>" } }
    assert_redirected_to kapa_text_path(id: text)
    text.reload
    assert_equal "Edited Letter", text.title
    assert_equal "<p>Edited</p>", text.body
  end

  test "destroy" do
    text = create_text
    assert_difference("Kapa::Text.count", -1) do
      delete kapa_text_path(text)
    end
    assert_response :success
  end

  test "export" do
    create_text
    get export_kapa_texts_path
    assert_response :success
    assert_equal "application/csv", response.media_type
  end
end
