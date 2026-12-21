module Decision
  # Registry of decision providers. Every provider answers the same interface:
  #   name           -> "classifier" | "embedding" | "gemini" | "ollama" | "openai"
  #   available?     -> [true/false, reason]
  #   decide(text:, context:) -> Decision::Result (raises ProviderError / Llm::Error)
  module Providers
    REGISTRY = {
      "classifier" => "Decision::Providers::Classifier",
      "embedding" => "Decision::Providers::Embedding",
      "gemini" => "Decision::Providers::Gemini",
      "ollama" => "Decision::Providers::Ollama",
      "openai" => "Decision::Providers::Openai"
    }.freeze

    module_function

    # "ollama" or, for benchmarks, "ollama:gemma3:1b" to pin a specific model.
    def build(name)
      base, model = name.to_s.split(":", 2)
      provider = REGISTRY.fetch(base) { raise ArgumentError, "Bilinmeyen karar sağlayıcısı: #{name}" }.constantize.new
      provider.model_override = model if model.present? && provider.respond_to?(:model_override=)
      provider
    end

    # What the manager panel shows: is each provider usable right now, and with which model.
    def status
      REGISTRY.keys.map do |name|
        provider = build(name)
        ok, reason = provider.available?
        { name: name, available: ok, reason: reason, model: (provider.model_name if ok), kind: provider.kind }
      rescue StandardError => e
        { name: name, available: false, reason: e.message.truncate(140), model: nil, kind: nil }
      end
    end
  end
end
