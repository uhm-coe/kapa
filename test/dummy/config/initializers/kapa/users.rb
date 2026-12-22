# Be sure to restart your server when you modify this file.
# KAPA users and roles. Loaded after config/initializers/kapa.rb, so available_routes is set.

### Users

Rails.configuration.user_status = [["No Access", "0"],["Active Guest" , "10"],["Active User" , "30"], ["Active User (Overridden)" , "40"]]
Rails.configuration.user_categories = [["LDAP", "ldap"],["Local" , "local"]]

### Roles

# Permissions to each kapa route
# R = Read (index and show)
# U = Update
# C = Create
# D = Destroy
# I = Import
# E = Export
# M = Manage
# Scope (<route>_scope): 10 = Assigned records, 20 = Assigned or Dept records, 30 = All records
Rails.configuration.roles = {}
Rails.configuration.roles["Admin"] = Rails.configuration.available_routes.each_with_object({}) {|route, permission|
  permission["#{route}"] = 'RUCDIEM'
  permission["#{route}_scope"] = '30'
}
Rails.configuration.roles["None"] = Rails.configuration.available_routes.each_with_object({}) {|route, permission|
  permission["#{route}"] = ''
  permission["#{route}_scope"] = '0'
}
