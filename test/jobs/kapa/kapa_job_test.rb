require "test_helper"

# Kapa::KapaJobBase (through Kapa::KapaJob): logging, failure emails to job_failure_email, write_csv.
class Kapa::KapaJobTest < ActiveSupport::TestCase
  class FailingJob < Kapa::KapaJob
    def perform = raise("boom")
  end

  class CsvJob < Kapa::KapaJob
    def perform(path, rows) = write_csv(path, rows)
  end

  setup do
    @email = Rails.configuration.try(:job_failure_email)
    Rails.configuration.job_failure_email = "help@example.com"
    ActionMailer::Base.deliveries.clear
  end

  teardown do
    Rails.configuration.job_failure_email = @email
  end

  test "a failure is emailed once to job_failure_email and raised" do
    assert_raises(RuntimeError) { FailingJob.perform_now }
    assert_equal 1, ActionMailer::Base.deliveries.size
    mail = ActionMailer::Base.deliveries.first
    assert_equal ["help@example.com"], mail.to
    assert_equal "Job Failed: Kapa::KapaJobTest::FailingJob", mail.subject
    assert_match "boom", mail.body.to_s
  end

  test "without job_failure_email a failure is only logged" do
    Rails.configuration.job_failure_email = nil
    assert_raises(RuntimeError) { FailingJob.perform_now }
    assert_empty ActionMailer::Base.deliveries
  end

  test "an ApplicationJob that includes it does not run it twice" do
    application_job = Class.new(ActiveJob::Base) { include Kapa::KapaJobBase }
    job = Class.new(application_job) do
      include Kapa::KapaJobBase
      def perform = raise("boom")
    end
    assert_raises(RuntimeError) { job.perform_now }
    assert_equal 1, ActionMailer::Base.deliveries.size
  end

  test "write_csv writes a header and rows, without line breaks" do
    Dir.mktmpdir do |dir|
      path = File.join(dir, "reports", "out.csv")
      CsvJob.perform_now(path, [{"name" => "A", "note" => "x\ny"}])
      assert_equal "name,note\nA,x y\n", File.read(path)
    end
  end
end
