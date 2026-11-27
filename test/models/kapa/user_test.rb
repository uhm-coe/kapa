require 'test_helper'

class Kapa::UserTest < ActiveSupport::TestCase
  test "stores the password as an scrypt hash" do
    user = create_user(password: "secret1")
    assert_not_equal "secret1", user.hashed_password
    assert Authlogic::CryptoProviders::SCrypt.matches?(user.hashed_password, "secret1", user.password_salt)
    assert user.valid_credential?("secret1")
    assert_not user.valid_credential?("wrong")
  end

  test "a local user requires a password of at least 5 characters" do
    person = Kapa::Person.create!(first_name: "Hello", last_name: "World")
    user = person.users.build(uid: "newuser", category: "local", status: 30)
    assert_not user.valid?
    assert_includes user.errors[:password], "can't be blank"

    user.password = "abc"
    assert_not user.valid?
    assert_includes user.errors[:password], "is too short (minimum is 5 characters)"
  end

  test "uid is downcased, unique, and taken from email when given" do
    user = create_user(uid: "MixedCase")
    assert_equal "mixedcase", user.reload.uid

    duplicate = Kapa::User.new(uid: "mixedcase", person: user.person, category: "local", password: "password")
    assert_not duplicate.valid?
    assert_includes duplicate.errors[:uid], "has already been taken"

    from_email = Kapa::User.new(email: "someone@example.com")
    from_email.valid?
    assert_equal "someone@example.com", from_email.uid
  end

  test "a local user's uid is copied to the person's email_alt" do
    user = create_user(uid: "copied")
    assert_equal "copied", user.person.reload.email_alt
  end

  test "apply_role sets a configured role and ignores an unknown one" do
    user = Kapa::User.new
    user.apply_role("Admin")
    assert_equal "Admin", user.role
    user.apply_role("No Such Role")
    assert_equal "Admin", user.role
  end

  test "Admin has every permission with the widest scope" do
    user = Kapa::User.new
    user.apply_role("Admin")
    %w[R U C D I E M].each { |code| assert user.check_permission(:kapa_persons, code), code }
    assert_equal 30, user.access_scope(:kapa_persons)
  end

  test "None has no permissions and no scope" do
    user = Kapa::User.new
    user.apply_role("None")
    %w[R U C D].each { |code| assert_not user.check_permission(:kapa_persons, code), code }
    assert_equal 0, user.access_scope(:kapa_persons)
  end

  test "a user without a role has no permissions" do
    user = Kapa::User.new
    assert_not user.check_permission(:kapa_persons, "R")
    assert_equal 0, user.access_scope(:kapa_persons)
  end

  test "status_desc, active? and local?" do
    user = Kapa::User.new(status: 30, category: "local")
    assert_equal "Active User", user.status_desc
    assert user.active?
    assert user.local?
    assert_not Kapa::User.new(status: 0, category: "ldap").active?
  end
end
