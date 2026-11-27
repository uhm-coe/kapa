require 'test_helper'

class Kapa::PersonTest < ActiveSupport::TestCase
  test "is invalid without a first or last name" do
    person = Kapa::Person.new
    assert_not person.valid?
    assert_includes person.errors[:last_name], "can't be blank"
    assert_includes person.errors[:first_name], "can't be blank"
  end

  test "full_name formats" do
    person = Kapa::Person.new(title: "Dr.", first_name: "Hello", middle_initial: "Q", last_name: "World")
    assert_equal "World, Hello", person.full_name
    assert_equal "Hello World", person.full_name(:ordered)
    assert_equal "Hello W", person.full_name(:short)
    assert_equal "Dr. Hello Q World", person.full_name(:all)
  end

  test "sanitizes phones, streets, cities, states and a blank id_number on save" do
    person = Kapa::Person.create!(first_name: "Hello", last_name: "World", id_number: "",
                                  cur_phone: "(808) 555-1234", cur_street: "1776 university ave", cur_city: "honolulu", cur_state: "hi")
    person.reload
    assert_equal "8085551234", person.cur_phone
    assert_equal "1776 University Ave", person.cur_street
    assert_equal "Honolulu", person.cur_city
    assert_equal "HI", person.cur_state
    assert_nil person.id_number
  end

  test "id_number must be unique among verified persons" do
    Kapa::Person.create!(first_name: "A", last_name: "One", id_number: "12345678", status: "V")
    duplicate = Kapa::Person.new(first_name: "B", last_name: "Two", id_number: "12345678", status: "V")
    assert_not duplicate.valid?
    assert_includes duplicate.errors[:id_number], "is already used."

    assert Kapa::Person.new(first_name: "C", last_name: "Three", id_number: "12345678", status: "N").valid?
  end

  test "type is stored as a comma-separated list" do
    person = Kapa::Person.create!(first_name: "Hello", last_name: "World", type: ["student", "", "staff"])
    assert_equal "student,staff", person.read_attribute_before_type_cast(:type)
    assert_equal ["student", "staff"], person.reload.type
  end

  test "ethnicity_desc looks up the ethnicity property" do
    Kapa::Property.create!(name: "ethnicity", code: "TEST", description: "Test Ethnicity")
    assert_equal "Test Ethnicity", Kapa::Person.new(ethnicity: "TEST").ethnicity_desc
  end

  test "preferred email and phone" do
    person = Kapa::Person.new(email_alt: "alt@example.com", cur_phone: "8085550000")
    assert_equal "alt@example.com", person.email_preferred
    assert_equal "8085550000", person.phone_preferred

    person.email = "main@example.com"
    person.mobile_phone = "8085551111"
    assert_equal "main@example.com", person.email_preferred
    assert_equal "8085551111", person.phone_preferred
  end

  test "verified? and deleted?" do
    assert Kapa::Person.new(status: "V").verified?
    assert Kapa::Person.new(status: "D").deleted?
    assert_not Kapa::Person.new(status: "N").verified?
  end

  test "letter_locals" do
    person = Kapa::Person.new(title: "Dr.", first_name: "Hello", last_name: "World", email_alt: "hello@example.com",
                              cur_street: "1776 University Ave", cur_city: "Honolulu", cur_state: "HI", cur_postal_code: "96822")
    locals = person.letter_locals
    assert_equal "Hello World", locals[:full_name]
    assert_equal "hello@example.com", locals[:email]
    assert_equal "Honolulu", locals[:cur_city]
    assert_equal Date.current.strftime("%B %d, %Y"), locals[:today]
  end

  test "letter_locals fill a letter template, HTML-escaped" do
    person = Kapa::Person.new(first_name: "Ann & Lee", last_name: "Smith", cur_street: "1 Main St", cur_city: "Hilo", cur_state: "HI", cur_postal_code: "96720")
    html = Kapa::Content.find_by!(title: "Sample Letter").to_html(locals: person.letter_locals)
    assert_includes html, "Ann &amp; Lee Smith"
    assert_includes html, "Hilo, HI 96720"
  end
end
