require 'test_helper'

class Kapa::UserSessionsControllerTest < ActionDispatch::IntegrationTest
  setup do
    @user = create_user(uid: "sessionuser", password: "secret1")
  end

  test "login page" do
    get new_kapa_user_session_path
    assert_response :success
  end

  test "logs in and reaches a protected page" do
    log_in(@user, "secret1")
    get kapa_persons_path
    assert_response :success
  end

  test "a wrong password does not log in" do
    post kapa_user_session_path, params: { user_session: { uid: "sessionuser", password: "wrong" } }
    assert_equal "Username/password do not match!", flash[:alert]

    get kapa_persons_path
    assert_redirected_to new_kapa_user_session_path
  end

  test "a user below active status is turned away" do
    guest = create_user(uid: "guestuser", status: 10)
    log_in(guest)

    get kapa_persons_path
    assert_redirected_to new_kapa_user_session_path
    assert_match "not authorized", flash[:alert]
  end

  test "logs out" do
    log_in(@user, "secret1")
    get kapa_logout_path
    assert_redirected_to new_kapa_user_session_path

    get kapa_persons_path
    assert_redirected_to new_kapa_user_session_path
  end

  test "rejects a login without a CSRF token" do
    ActionController::Base.allow_forgery_protection = true
    post kapa_user_session_path, params: { user_session: { uid: "sessionuser", password: "secret1" } }
    assert_response :unprocessable_entity
  ensure
    ActionController::Base.allow_forgery_protection = false
  end
end
