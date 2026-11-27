require 'test_helper'

class Kapa::FormTemplatesControllerTest < ActionDispatch::IntegrationTest
  setup do
    log_in_as_admin
    @form_template = Kapa::FormTemplate.find_by!(title: "Sample Form")
  end

  test "show lists the fields" do
    get kapa_form_template_path(@form_template)
    assert_response :success
    assert_includes response.body, "Preferred contact"
  end

  test "new" do
    get new_kapa_form_template_path
    assert_response :success
  end

  test "create" do
    assert_difference("Kapa::FormTemplate.count") do
      post kapa_form_templates_path, params: { form_template: { title: "Intake", type: "simple" } }
    end
    form_template = Kapa::FormTemplate.find_by!(title: "Intake")
    assert_redirected_to kapa_form_template_path(id: form_template)
    assert_equal "Form Template was successfully created.", flash[:notice]
  end

  test "create without a title does not save" do
    assert_no_difference("Kapa::FormTemplate.count") do
      post kapa_form_templates_path, params: { form_template: { type: "simple" } }
    end
    assert_match "can't be blank", flash[:alert]
  end

  test "update" do
    patch kapa_form_template_path(@form_template), params: { form_template: { title: "Renamed Form" } }
    assert_redirected_to kapa_form_template_path(id: @form_template)
    assert_equal "Renamed Form", @form_template.reload.title
  end

  test "destroy an empty template" do
    form_template = Kapa::FormTemplate.create!(title: "Empty", type: "simple")
    assert_difference("Kapa::FormTemplate.count", -1) do
      delete kapa_form_template_path(form_template)
    end
    assert_redirected_to kapa_form_templates_path
  end

  test "destroy refuses a template with fields" do
    assert_no_difference("Kapa::FormTemplate.count") do
      delete kapa_form_template_path(@form_template)
    end
    assert_match "contains one or more fields", flash[:alert]
  end
end
