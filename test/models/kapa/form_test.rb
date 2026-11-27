require 'test_helper'

class Kapa::FormTest < ActiveSupport::TestCase
  setup do
    @form_template = Kapa::FormTemplate.create!(title: "Test Form", type: "simple")
  end

  test "is invalid without a form template" do
    form = Kapa::Form.new
    assert_not form.valid?
    assert_includes form.errors[:form_template_id], "can't be blank"
  end

  test "serialized fields round-trip through the yml column" do
    # The yml column is YAML; these types need use_yaml_unsafe_load (or a permitted-classes list) to load back.
    value = { date: Date.new(2026, 11, 26), time: Time.zone.local(2026, 11, 26, 9, 30), amount: BigDecimal("12.50"),
              choice: :yes, list: ["a", "b"], nested: { key: "value" } }
    form = Kapa::Form.create!(form_template: @form_template)
    form.serialize(:answers, value)
    form.save!

    assert_equal value, Kapa::Form.find(form.id).deserialize(:answers)
  end

  test "update_serialized_attributes merges into the existing values" do
    form = Kapa::Form.create!(form_template: @form_template)
    form.update_serialized_attributes!(:answers, { first: "1" })
    form.update_serialized_attributes!(:answers, { second: "2" })

    assert_equal({ first: "1", second: "2" }, Kapa::Form.find(form.id).deserialize(:answers))
  end

  test "ext reads the _ext values as an OpenStruct" do
    form = Kapa::Form.create!(form_template: @form_template)
    form.update_ext!(color: "green")
    assert_equal "green", Kapa::Form.find(form.id).ext.color
  end

  test "the json column round-trips a hash" do
    form = Kapa::Form.create!(form_template: @form_template, json: { "answers" => { "q1" => "yes", "count" => 2 } })
    assert_equal({ "answers" => { "q1" => "yes", "count" => 2 } }, Kapa::Form.find(form.id).json)
  end

  test "submit sets submitted_at and locks the form" do
    form = Kapa::Form.create!(form_template: @form_template)
    assert_not form.lock?

    form.submit
    form.reload
    assert form.lock?
    assert_not_nil form.submitted_at
    assert_equal form.submitted_at, form.document_date
  end

  test "document fields" do
    form = Kapa::Form.create!(form_template: @form_template)
    assert_equal "FR" + form.id.to_s.rjust(8, "0"), form.document_id
    assert_equal "Form", form.document_type
    assert_equal "Test Form", form.document_title
  end
end
