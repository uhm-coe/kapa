require 'test_helper'

class Kapa::UserSessionTest < ActiveSupport::TestCase
  include Authlogic::TestCase
  setup :activate_authlogic

  test "uses the kapa_user_credentials cookie" do
    # Rack 3 rejects the cookie name Authlogic derives from the namespaced class.
    assert_equal "kapa_user_credentials", Kapa::UserSession.cookie_key
  end

  test "verifies passwords with User#valid_credential?" do
    assert_equal :valid_credential?, Kapa::UserSession.verify_password_method
  end

  test "logs in with a valid uid and password" do
    user = create_user(uid: "sessionuser", password: "secret1")
    session = Kapa::UserSession.new(uid: "sessionuser", password: "secret1")
    assert session.save
    assert_equal user, session.user
  end

  test "rejects a wrong password" do
    create_user(uid: "sessionuser", password: "secret1")
    session = Kapa::UserSession.new(uid: "sessionuser", password: "wrong")
    assert_not session.save
  end
end
