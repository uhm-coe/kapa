require 'test_helper'

# ApplicationControllerBase rescues StandardError: in production it renders errors/500, elsewhere it re-raises.
class Kapa::ErrorHandlingTest < ActionDispatch::IntegrationTest
  setup do
    log_in_as_admin
  end

  def get_failing_page
    stub_singleton(Kapa::Property, :search, ->(**) { raise "Something broke" }) do
      get kapa_properties_path, params: { filter: { name: "term" } }
    end
  end

  test "renders the error page in production" do
    stub_singleton(Rails, :env, ActiveSupport::EnvironmentInquirer.new("production")) do
      get_failing_page
    end
    assert_response :internal_server_error
    assert_match(/[0-9a-f-]{36}/, response.body, "the page should show the error id")
  end

  test "re-raises outside production" do
    error = assert_raises(RuntimeError) { get_failing_page }
    assert_equal "Something broke", error.message
  end
end
