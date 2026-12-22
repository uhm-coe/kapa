# Be sure to restart your server when you modify this file.
# KAPA settings. This file has the core settings and the admin UI; the other topics are in config/initializers/kapa/
# (users and roles, authentication, files, mail). See CONFIGURATION.md.

### Core

# Location of your public key to encrypt database fields
Rails.configuration.public_key = "#{Rails.root}/config/kapa.pub"

# Regular expression for campus ID and email
Rails.configuration.regex_id_number = '^[\d]{8}$' # Exactly 8 digits
Rails.configuration.regex_email = '^[A-Z0-9_%+-]+@hawaii.edu$'

# Available routes (each needs a role permission in kapa/users.rb; Admin and None get them all)
Rails.configuration.available_routes = %w{
  kapa_persons
  kapa_files
  kapa_forms
  kapa_form_templates
  kapa_form_template_fields
  kapa_contents
  kapa_users
  kapa_user_assignments
  kapa_notifications
  kapa_properties
  kapa_terms
}

# A field used for serializing data
Rails.configuration.serialize_field = :yml

# Staff-editable contents (Kapa::Content: emails and PDFs) by type and code (default: none)
# Rails.configuration.contents = YAML.load_file(Rails.root.join("config/contents_metadata.yml")).transform_values do |entries|
#   entries.transform_values { |entry| entry.transform_keys(&:to_sym) }
# end

# Gets an email with the backtrace when a job fails (default: failures are only logged)
# Rails.configuration.job_failure_email = "help@example.edu"

### Admin UI

# Default items per page on list views
Rails.configuration.items_per_page = 20

# Selections for pagination on list views
Rails.configuration.items_per_page_selections = [10, 20, 30, 40, 50]

# Default list filter
Rails.configuration.filter_defaults = {
   :key => "",
   :active => 1,
   :property => "dept",
   :date_start => Date.today,
   :date_end => Date.today,
   :per_page => Rails.configuration.items_per_page
}

# Save user filter to the user model instead of the session (default: off)
# Rails.configuration.filter_save = true

# Configure bootswatch theme (Run rake tmp:cache:clear after updating this)
Rails.configuration.theme = "spacelab"

# Bootstrap form helpers (form-controls and labels are automatically defined for the helpers listed below)
Rails.configuration.form_helpers = %w{
  text_field
  password_field
  color_field
  date_field
  datetime_field
  datetime_local_field
  email_field
  month_field
  number_field
  range_field
  search_field
  telephone_field
  time_field
  url_field
  week_field
  file_field
  text_area
  date_picker
  datetime_picker
  time_picker
  select
  person_select
  content_select
  model_select
  property_select
  history_select
  user_select
  check_box
  radio_button
  static
}
