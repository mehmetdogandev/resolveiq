module Decision
  # A provider could not produce a decision (quota, timeout, HTTP error, not configured).
  class ProviderError < StandardError; end
end
