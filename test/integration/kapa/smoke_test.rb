require 'test_helper'

# A logged-in admin can open every index page. Catches routing, permission-name and view breaks.
class Kapa::SmokeTest < ActionDispatch::IntegrationTest
  setup do
    log_in_as_admin
  end

  %w[persons files forms form_templates texts contents properties users].each do |name|
    test "#{name} index" do
      get send("kapa_#{name}_path")
      assert_response :success
    end
  end

  test "root redirects an admin to a page that loads" do
    get kapa_root_path
    follow_redirect! while response.redirect?
    assert_response :success
  end
end
