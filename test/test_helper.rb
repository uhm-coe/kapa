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

class ActiveSupport::TestCase
  self.file_fixture_path = File.expand_path("fixtures/files", __dir__)

  # Creates a local user (and its person) inside the test transaction.
  def create_user(uid: "test_admin", password: "password", role: "Admin", status: 30, category: "local")
    person = Kapa::Person.create!(last_name: "User", first_name: "Test")
    user = person.users.build(uid: uid, category: category, status: status)
    user.password = password
    user.apply_role(role)
    user.save!
    user
  end

  # Replaces a singleton method for the duration of the block. Minitest 6 no longer ships minitest/mock.
  # The value is returned as is, or called with the method's arguments if it is a Proc.
  def stub_singleton(object, method_name, value)
    original = object.method(method_name)
    object.define_singleton_method(method_name) { |*args, **kwargs| value.is_a?(Proc) ? value.call(*args, **kwargs) : value }
    yield
  ensure
    object.define_singleton_method(method_name, original)
  end
end

class ActionDispatch::IntegrationTest
  # Logs in through the login form.
  def log_in(user, password = "password")
    post kapa_user_session_path, params: { user_session: { uid: user.uid, password: password } }
    assert_redirected_to kapa_root_path
    user
  end

  # Creates an admin user inside the test transaction and logs in.
  def log_in_as_admin
    log_in(create_user)
  end
end

load "#{Kapa::Engine.root}/test/dummy/db/seeds.rb"

