# Configure Rails Environment
ENV["RAILS_ENV"] = "test"

require File.expand_path("../../test/dummy/config/environment.rb",  __FILE__)
ActiveRecord::Migrator.migrations_paths = [File.expand_path("../../test/dummy/db/migrate", __FILE__)]
require "rails/test_help"

# Filter out Minitest backtrace while allowing backtrace from other libraries
# to be shown.
Minitest.backtrace_filter = Minitest::BacktraceFilter.new

# Load support files
Dir["#{File.dirname(__FILE__)}/support/**/*.rb"].each { |f| require f }

# Load fixtures from the engine
#if ActiveSupport::TestCase.respond_to?(:fixture_path=)
#  ActiveSupport::TestCase.fixture_path = File.expand_path("../fixtures", __FILE__)
#  ActiveSupport::TestCase.fixtures :all
#end

require "authlogic/test_case"

# SCrypt is tuned to spend about 0.2s per password hash. Keep it cheap in tests; the hash format does not change.
Authlogic::CryptoProviders::SCrypt.max_time = 0.001

class ActionDispatch::IntegrationTest
  # Creates an admin user inside the test transaction and logs in through the login form.
  def log_in_as_admin
    person = Kapa::Person.create!(last_name: "Admin", first_name: "Test")
    user = person.users.build(uid: "test_admin", category: "local", status: 30)
    user.password = "password"
    user.apply_role("Admin")
    user.save!
    post kapa_user_session_path, params: { user_session: { uid: "test_admin", password: "password" } }
    assert_redirected_to kapa_root_path
    user
  end
end

load "#{Kapa::Engine.root}/test/dummy/db/seeds.rb"

