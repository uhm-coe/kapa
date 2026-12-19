# Base class for the engine's jobs: the app's ApplicationJob plus Kapa::KapaJobBase (logging to log/jobs.log, failure
# emails, write_csv).
class Kapa::KapaJob < ::ApplicationJob
  include Kapa::KapaJobBase

  queue_as :default
end
