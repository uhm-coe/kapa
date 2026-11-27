require 'test_helper'

class Kapa::UserAssignmentsControllerTest < ActionDispatch::IntegrationTest
  setup do
    @admin = log_in_as_admin
    @form = Kapa::Form.create!(form_template: Kapa::FormTemplate.find_by!(title: "Sample Form"), person: Kapa::Person.find(1))
    @return_path = "/kapa/persons"
  end

  test "new" do
    get new_kapa_user_assignment_path, params: { assignable_id: @form.id, assignable_type: "Kapa::Form" }
    assert_response :success
  end

  test "create" do
    assert_difference("Kapa::UserAssignment.count") do
      post kapa_user_assignments_path(return_path: @return_path),
           params: { user_assignment: { assignable_type: "Kapa::Form", assignable_id: @form.id, user_id: @admin.id, task: "review" } }
    end
    assert_redirected_to @return_path
    assert_equal [@admin], @form.users.to_a
  end

  test "update" do
    assignment = Kapa::UserAssignment.create!(assignable: @form, user: @admin, task: "review")
    patch kapa_user_assignment_path(assignment, return_path: @return_path), params: { user_assignment: { task: "approve" } }
    assert_redirected_to @return_path
    assert_equal "approve", assignment.reload.task
  end

  test "destroy" do
    assignment = Kapa::UserAssignment.create!(assignable: @form, user: @admin, task: "review")
    assert_difference("Kapa::UserAssignment.count", -1) do
      delete kapa_user_assignment_path(assignment, return_path: @return_path)
    end
    assert_redirected_to @return_path
  end
end
