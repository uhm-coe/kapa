require 'test_helper'

class Kapa::UsersControllerTest < ActionDispatch::IntegrationTest
  setup do
    @admin = log_in_as_admin
  end

  test "show" do
    get kapa_user_path(@admin)
    assert_response :success
    assert_includes response.body, "admin"
  end

  test "new" do
    get new_kapa_user_path
    assert_response :success
  end

  test "create with a new person uses the email name as uid" do
    assert_difference(["Kapa::User.count", "Kapa::Person.count"]) do
      post kapa_users_path, params: { person: { last_name: "Newuser", first_name: "Test", email: "newuser@example.com" } }
    end
    user = Kapa::User.find_by!(uid: "newuser")
    assert_redirected_to kapa_user_path(id: user)
    assert_equal "local", user.category
    assert_equal "Newuser", user.person.last_name
  end

  test "create for an existing person" do
    person = Kapa::Person.create!(last_name: "Existing", first_name: "Test", email: "existing@example.com")
    assert_difference("Kapa::User.count") do
      post kapa_users_path, params: { person_id: person.id }
    end
    assert_equal person, Kapa::User.find_by!(uid: "existing").person
  end

  test "create without names does not save" do
    assert_no_difference("Kapa::User.count") do
      post kapa_users_path, params: { person: { email: "nobody@example.com" } }
    end
    assert_match "can't be blank", flash[:alert]
  end

  test "update changes the status and role" do
    user = create_user(uid: "staff", role: "None")
    patch kapa_user_path(user), params: { user: { status: "10", role: "Admin" } }
    assert_redirected_to kapa_user_path(id: user)
    user.reload
    assert_equal 10, user.status
    assert_equal "Admin", user.role
  end
end
