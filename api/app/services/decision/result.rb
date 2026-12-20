module Decision
  # What a provider returns. `provider` and `model` always name what actually ran.
  Result = Struct.new(:fields, :confidences, :provider, :model, :latency_ms, :tokens_in, :tokens_out,
                      :cost_usd, :explanation, keyword_init: true) do
    def schema_errors
      Schema.errors(fields || {}, confidences || {})
    end
  end
end
