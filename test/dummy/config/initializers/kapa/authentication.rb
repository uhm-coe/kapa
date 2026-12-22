# Be sure to restart your server when you modify this file.
# KAPA authentication: local passwords (Authlogic), CAS single sign-on and LDAP. CAS and LDAP are off until set.

### Authlogic

# Options passed to acts_as_authentic in Kapa::User
Rails.configuration.acts_as_authentic_options = {}

### CAS (off without cas_host)

# Rails.configuration.cas_host = Rails.env.production? ? "https://authn.hawaii.edu" : "https://cas-test.its.hawaii.edu"
# Rails.configuration.cas_login_path = "/cas/login"
# Rails.configuration.cas_validate_path = "/cas/validate"
# Rails.configuration.cas_logout_path = "/cas/logout"

### LDAP (off without ldap_settings; see CONFIGURATION.md, "LDAP")

# Rails.configuration.ldap_base = "ou=people,dc=hawaii,dc=edu"
# Rails.configuration.ldap_settings = {
#   :host => "ldap.hawaii.edu",
#   :port => 389,
#   :encryption => {:method => :simple},
#   :auth => {:username => Rails.application.credentials.ldap_uh_username,
#             :password => Rails.application.credentials.ldap_uh_password}
# }

# LDAP attributes for Person fields (default below; set only the ones that differ)
# Rails.configuration.ldap_person_attr_map = {
#   :uid => "uid",
#   :first_name => "givenName",
#   :last_name => "sn",
#   :email => "mail",
#   :id_number => "employeeNumber"
# }
