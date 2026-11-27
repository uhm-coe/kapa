require 'test_helper'

class Kapa::FormsControllerTest < ActionDispatch::IntegrationTest
  setup do
    log_in_as_admin
    @person = Kapa::Person.find(1)
    @form_template = Kapa::FormTemplate.find_by!(title: "Sample Form")
  end

  def create_form
    Kapa::Form.create!(form_template: @form_template, person: @person)
  end

  test "create" do
    assert_difference("Kapa::Form.count") do
      post kapa_forms_path, params: { form: { form_template_id: @form_template.id, person_id: @person.id }, return_path: kapa_person_path(@person) }
    end
    assert_redirected_to kapa_person_path(@person)
    assert_equal "Form was successfully created.", flash[:notice]
    assert_equal @person, Kapa::Form.last.person
  end

  test "create without a form template does not save" do
    assert_no_difference("Kapa::Form.count") do
      post kapa_forms_path, params: { form: { person_id: @person.id }, return_path: kapa_person_path(@person) }
    end
    assert_match "can't be blank", flash[:alert]
  end

  test "show" do
    form = create_form
    get kapa_form_path(form)
    assert_response :success
    assert_includes response.body, "Sample Form"
  end

  test "update stores the answers" do
    form = create_form
    patch kapa_form_path(form), params: { form: { note: "Reviewed" }, form_ext: { comment: "Looks good" } }
    assert_redirected_to kapa_form_path(id: form)
    form.reload
    assert_equal "Reviewed", form.note
    assert_equal "Looks good", form.ext.comment
  end

  test "destroy" do
    form = create_form
    assert_difference("Kapa::Form.count", -1) do
      delete kapa_form_path(form)
    end
    assert_response :success
  end
end
