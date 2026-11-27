require 'test_helper'

class Kapa::FormTemplateFieldsControllerTest < ActionDispatch::IntegrationTest
  setup do
    log_in_as_admin
    @form_template = Kapa::FormTemplate.find_by!(title: "Sample Form")
    @field = @form_template.form_template_fields.find_by!(label: "Comment")
  end

  test "create" do
    assert_difference("@form_template.form_template_fields.count") do
      post kapa_form_template_fields_path(form_template_id: @form_template),
           params: { form_template_field: { form_template_id: @form_template.id, label: "Birth date", type: "date_field", sequence: "7" } }
    end
    field = @form_template.form_template_fields.find_by!(label: "Birth date")
    assert_equal "birth date", field.name  # label.underscore keeps the space
    assert_redirected_to kapa_form_template_path(id: @form_template, label_panel: field.id)
    assert_equal "Field was successfully created.", flash[:notice]
  end

  test "create without a label does not save" do
    assert_no_difference("Kapa::FormTemplateField.count") do
      post kapa_form_template_fields_path(form_template_id: @form_template),
           params: { form_template_field: { form_template_id: @form_template.id, type: "text_field" } }
    end
    assert_match "can't be blank", flash[:alert]
  end

  test "update" do
    patch kapa_form_template_field_path(@field), params: { form_template_field: { label: "Comments" }, form_template_field_ext: { rows: "5" } }
    assert_redirected_to kapa_form_template_path(id: @form_template)
    @field.reload
    assert_equal "Comments", @field.label
    assert_equal "5", @field.ext.rows
  end

  test "destroy" do
    assert_difference("Kapa::FormTemplateField.count", -1) do
      delete kapa_form_template_field_path(@field)
    end
    assert_redirected_to kapa_form_template_path(id: @form_template)
    assert_equal "Field was successfully deleted.", flash[:notice]
  end
end
