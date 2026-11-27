require 'test_helper'

# The sample data that test_helper loads from db/seeds.rb before each test.
class Kapa::SeedsTest < ActiveSupport::TestCase
  test "csv fixtures" do
    assert_equal "Gardner", Kapa::Person.find(1).last_name
    assert Kapa::Property.where(name: "term").exists?
    assert_equal "pdf", Kapa::Content.find_by!(title: "Sample Letter").type
  end

  test "the admin user can log in with admin/admin" do
    admin = Kapa::User.find_by!(uid: "admin")
    assert_equal "Admin, User", admin.person.full_name
    assert admin.valid_credential?("admin")
    assert admin.check_permission(:kapa_persons, "R")
  end

  test "the sample form template has its fields" do
    form_template = Kapa::FormTemplate.find_by!(title: "Sample Form")
    assert_equal ["Name", "Email", "Phone", "Preferred contact", "Department", "Comment"], form_template.form_template_fields.map(&:label)
    # Field options live in yml (Rails.configuration.serialize_field), read through ext as the form view does.
    assert_equal "dept", form_template.form_template_fields.find_by(label: "Department").ext.property_name
    assert_equal "Home, Business, Mobile", form_template.form_template_fields.find_by(label: "Preferred contact").ext.choices
  end

  test "each test starts from the same data" do
    Kapa::Person.find(1).update!(last_name: "Changed")
    Kapa::User.find_by!(uid: "admin").destroy
    # Rolled back after this test; the other tests assert the original values.
    assert_equal "Changed", Kapa::Person.find(1).last_name
  end
end
