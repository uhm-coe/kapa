require 'test_helper'

class Kapa::PersonsControllerTest < ActionDispatch::IntegrationTest
  setup do
    log_in_as_admin
    @person = Kapa::Person.find(1)
  end

  test "index finds persons by name" do
    get kapa_persons_path, params: { filter: { key: @person.last_name } }
    assert_response :success
    assert_includes response.body, @person.first_name
  end

  test "index as json" do
    get kapa_persons_path(format: :json), params: { filter: { key: @person.last_name } }
    assert_response :success
    assert_includes response.parsed_body["persons"].map { |p| p["person_id"] }, @person.id
  end

  test "show" do
    get kapa_person_path(@person)
    assert_response :success
    assert_includes response.body, @person.last_name
  end

  test "show offers active letter templates" do
    Kapa::Content.find_by!(title: "Sample Letter").dup.tap { |c| c.title = "Old Letter"; c.active = false; c.save! }
    get kapa_person_path(@person)
    assert_select "#letter_dialog select[name=content_id] option", text: "Sample Letter"
    assert_select "#letter_dialog select[name=content_id] option", text: "Old Letter", count: 0
  end

  test "new" do
    get new_kapa_person_path
    assert_response :success
  end

  test "create" do
    assert_difference("Kapa::Person.count") do
      post kapa_persons_path, params: { person: { last_name: "Newperson", first_name: "Test", email: "new@example.com" } }
    end
    person = Kapa::Person.find_by!(last_name: "Newperson")
    assert_redirected_to kapa_person_path(id: person)
    assert_equal "Person was successfully created.", flash[:notice]
  end

  test "create without names does not save" do
    assert_no_difference("Kapa::Person.count") do
      post kapa_persons_path, params: { person: { email: "new@example.com" } }
    end
    assert_match "can't be blank", flash[:alert]
  end

  test "update" do
    patch kapa_person_path(@person), params: { person: { cur_city: "hilo" }, person_ext: { nickname: "Z" } }
    assert_redirected_to kapa_person_path(id: @person)
    assert_equal "Person was successfully updated.", flash[:notice]
    @person.reload
    assert_equal "Hilo", @person.cur_city
    assert_equal "Z", @person.ext.nickname
  end

  test "update merges into a verified person" do
    duplicate = Kapa::Person.create!(last_name: @person.last_name, first_name: @person.first_name, cur_phone: "8085550000")
    patch kapa_person_path(duplicate), params: { person_id_verified: @person.id }

    assert_redirected_to kapa_person_path(id: @person)
    assert_equal "8085550000", @person.reload.cur_phone
    assert_equal "D", duplicate.reload.status
  end
end
