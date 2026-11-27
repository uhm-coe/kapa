require 'test_helper'

# After a CAS login, the user is sent back to the redirect_to given on the login page, but only within this host.
class Kapa::RedirectTest < ActionDispatch::IntegrationTest
  setup do
    @user = create_user(uid: "casuser", category: "ldap")
  end

  def log_in_with_cas(redirect_to)
    get new_kapa_user_session_path, params: { redirect_to: redirect_to }
    stub_singleton(Kapa::Cas, :defined?, true) do
      stub_singleton(Kapa::Cas, :authenticate, ->(ticket, service) { ticket == "valid" ? "casuser" : nil }) do
        get kapa_user_session_validate_path, params: { ticket: "valid" }
      end
    end
  end

  test "redirects to a local path" do
    log_in_with_cas("/kapa/persons")
    assert_redirected_to "/kapa/persons"
  end

  test "refuses to redirect to another host" do
    assert_raises(ActionController::Redirecting::UnsafeRedirectError) do
      log_in_with_cas("https://evil.example.com/phish")
    end
  end

  test "an invalid ticket does not log in" do
    get new_kapa_user_session_path
    stub_singleton(Kapa::Cas, :defined?, true) do
      stub_singleton(Kapa::Cas, :authenticate, nil) do
        get kapa_user_session_validate_path, params: { ticket: "bad" }
      end
    end
    assert_redirected_to new_kapa_user_session_path
    assert_match "Unable to validate the ticket", flash[:alert]
  end
end
