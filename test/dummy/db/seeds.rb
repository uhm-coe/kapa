# Sample data for development (bin/rails db:seed or db:setup). test/test_helper.rb also loads it before each test.
# Each fixture set replaces all rows of its table.

ActiveRecord::FixtureSet.create_fixtures(
  "#{Kapa::Engine.root}/test/fixtures",
  %w[properties persons contents form_templates form_template_fields],
  "properties" => Kapa::Property,
  "persons" => Kapa::Person,
  "contents" => Kapa::Content,
  "form_templates" => Kapa::FormTemplate,
  "form_template_fields" => Kapa::FormTemplateField
)

# Admin user, admin/admin
Kapa::User.delete_all
person = Kapa::Person.create!(last_name: "Admin", first_name: "User")
user = person.users.build(uid: "admin", category: "local", status: 30)
user.password = "admin"
user.apply_role("Admin")
user.save!
