require 'test_helper'

class Kapa::FilesControllerTest < ActionDispatch::IntegrationTest
  setup do
    log_in_as_admin
    @person = Kapa::Person.find(1)
  end

  teardown do
    FileUtils.rm_rf(File.join(Rails.configuration.attachment_root.to_s, "kapa", "files"))
  end

  def upload
    fixture_file_upload("sample.pdf", "application/pdf")
  end

  def create_file
    Kapa::File.create!(name: "Sample", person: @person, data: file_fixture("sample.pdf").open)
  end

  test "create uploads a file" do
    assert_difference("Kapa::File.count") do
      post kapa_files_path, params: { file: { person_id: @person.id, data: upload }, return_path: kapa_person_path(@person) }
    end
    file = Kapa::File.last
    assert_redirected_to kapa_person_path(@person)
    assert_equal "File was successfully uploaded.", flash[:notice]
    assert_equal "sample.pdf", file.name
    assert_equal "admin", file.uploaded_by
  end

  test "create without a file does not save" do
    assert_no_difference("Kapa::File.count") do
      post kapa_files_path, params: { file: { person_id: @person.id }, return_path: kapa_person_path(@person) }
    end
    assert_match "No file was specified", flash[:warning]
  end

  test "show" do
    file = create_file
    get kapa_file_path(file)
    assert_response :success
    assert_includes response.body, "Sample"
  end

  test "show downloads the file" do
    file = create_file
    get kapa_file_path(file, format: :file)
    assert_response :success
    assert_equal file_fixture("sample.pdf").binread, response.body
    assert_equal "application/pdf", response.media_type
  end

  test "update" do
    file = create_file
    patch kapa_file_path(file), params: { file: { name: "Renamed", note: "Checked" } }
    assert_redirected_to kapa_person_path(id: @person, artifacts_modal: "show")
    file.reload
    assert_equal "Renamed", file.name
    assert_equal "Checked", file.note
  end

  test "destroy" do
    file = create_file
    assert_difference("Kapa::File.count", -1) do
      delete kapa_file_path(file)
    end
    assert_response :success
  end
end
