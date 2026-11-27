require 'test_helper'

class Kapa::PropertyTest < ActiveSupport::TestCase
  setup do
    @property = Kapa::Property.create!(name: "test_status", code: "A", description: "Active", description_short: "Act", category: "Open")
  end

  test "is invalid without a name or code" do
    property = Kapa::Property.new
    assert_not property.valid?
    assert_includes property.errors[:name], "can't be blank"
    assert_includes property.errors[:code], "can't be blank"
  end

  test "is invalid if the code is already taken for the same name" do
    property = Kapa::Property.new(name: "test_status", code: "A")
    assert_not property.valid?
    assert_includes property.errors[:code], "has already been taken"
  end

  test "allows the same code for a different name" do
    assert Kapa::Property.new(name: "test_other", code: "A").valid?
  end

  test "create sets sequence to 0 by default" do
    assert_equal 0, @property.reload.sequence
  end

  test "create keeps a given sequence" do
    property = Kapa::Property.create!(name: "test_status", code: "B", sequence: 5)
    assert_equal 5, property.reload.sequence
  end

  test "find decodes a hashid" do
    assert_equal @property, Kapa::Property.find(@property.to_param)
  end

  test "update changes the attributes" do
    @property.update!(description: "Activated", active: false)
    @property.reload
    assert_equal "Activated", @property.description
    assert_equal false, @property.active
  end

  test "destroy removes the record" do
    assert_difference("Kapa::Property.count", -1) { @property.destroy }
    assert_not Kapa::Property.exists?(@property.id)
  end

  test "lookup methods return the property values" do
    assert_equal "Active", Kapa::Property.lookup_description("test_status", "A")
    assert_equal "Act", Kapa::Property.lookup_description_short("test_status", "A")
    assert_equal "Open", Kapa::Property.lookup_category("test_status", "A")
  end

  test "lookup methods fall back to the code, or a given default, for an unknown code" do
    assert_equal "Z", Kapa::Property.lookup_description("test_status", "Z")
    assert_equal "Unknown", Kapa::Property.lookup_description("test_status", "Z", "Unknown")
  end

  test "the lookup cache is refreshed on save and destroy" do
    @property.update!(description: "Activated")
    assert_equal "Activated", Kapa::Property.lookup_description("test_status", "A")

    @property.destroy
    assert_equal "A", Kapa::Property.lookup_description("test_status", "A")
  end

  test "selections returns active properties as [description, code], highest sequence first" do
    Kapa::Property.create!(name: "test_status", code: "B", description: "Billed", sequence: 9)
    Kapa::Property.create!(name: "test_status", code: "C", description: "Closed", active: false)

    assert_equal [["Billed", "B"], ["Active", "A"]], Kapa::Property.selections(name: "test_status")
    assert_equal [["B/Billed", "B"], ["A/Active", "A"]], Kapa::Property.selections(name: "test_status", include_code: true)
  end

  test "keys returns the active codes" do
    Kapa::Property.create!(name: "test_status", code: "C", active: false)
    assert_equal ["A"], Kapa::Property.keys("test_status")
  end

  test "append creates a property, or updates the existing one" do
    property = Kapa::Property.append("test_status", "N")
    assert_equal "N", property.description

    assert_no_difference("Kapa::Property.count") do
      Kapa::Property.append("test_status", "N", description: "New")
    end
    assert_equal "New", property.reload.description
  end

  test "search filters by name and active" do
    Kapa::Property.create!(name: "test_status", code: "C", active: false)

    assert_equal %w[A C], Kapa::Property.search(filter: { name: "test_status" }).map(&:code).sort
    assert_equal %w[A], Kapa::Property.search(filter: { name: "test_status", active: true }).map(&:code)
  end
end
