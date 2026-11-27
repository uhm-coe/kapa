require 'test_helper'

class Kapa::PropertiesControllerTest < ActionDispatch::IntegrationTest
  setup do
    @property = Kapa::Property.create!(name: "test_status", code: "A", description: "Zebra Status")
  end

  test "requires login" do
    get kapa_properties_path
    assert_redirected_to new_kapa_user_session_path
  end

  test "index lists the properties for the filtered name" do
    log_in_as_admin
    get kapa_properties_path, params: { filter: { name: "test_status" } }
    assert_response :success
    assert_includes response.body, "Zebra Status"
  end

  test "show" do
    log_in_as_admin
    get kapa_property_path(@property)
    assert_response :success
    assert_includes response.body, "test_status/A"
  end

  test "new" do
    log_in_as_admin
    get new_kapa_property_path
    assert_response :success
  end

  test "create" do
    log_in_as_admin
    assert_difference("Kapa::Property.count") do
      post kapa_properties_path, params: { property: { name: "test_status", code: "B", description: "Billed", sequence: "3" } }
    end

    property = Kapa::Property.find_by!(name: "test_status", code: "B")
    assert_redirected_to kapa_property_path(id: property)
    assert_equal "System property was successfully created.", flash[:notice]
    assert_equal "Billed", property.description
    assert_equal 3, property.sequence
  end

  # Error cases check what was saved and the message, not the response, so they hold if
  # the actions later render the form with 422 for Turbo instead of redirecting.
  test "create with a duplicate code does not save" do
    log_in_as_admin
    assert_no_difference("Kapa::Property.count") do
      post kapa_properties_path, params: { property: { name: "test_status", code: "A" } }
    end
    assert_match "has already been taken", flash[:alert]
  end

  test "update" do
    log_in_as_admin
    patch kapa_property_path(@property), params: { property: { description: "Activated", active: "0" } }

    assert_redirected_to kapa_property_path(id: @property)
    assert_equal "System property was successfully updated.", flash[:notice]
    @property.reload
    assert_equal "Activated", @property.description
    assert_equal false, @property.active
  end

  test "update stores extra fields in ext" do
    log_in_as_admin
    patch kapa_property_path(@property), params: { property: { description: "Zebra Status" }, property_ext: { color: "green" } }

    assert_redirected_to kapa_property_path(id: @property)
    assert_equal "green", @property.reload.ext.color
  end

  test "update with a blank code does not save" do
    log_in_as_admin
    patch kapa_property_path(@property), params: { property: { code: "" } }

    assert_match "can't be blank", flash[:alert]
    assert_equal "A", @property.reload.code
  end

  test "destroy" do
    log_in_as_admin
    assert_difference("Kapa::Property.count", -1) do
      delete kapa_property_path(@property)
    end
    assert_redirected_to kapa_properties_path
    assert_response :see_other
    assert_equal "System property was successfully deleted.", flash[:notice]
  end
end
