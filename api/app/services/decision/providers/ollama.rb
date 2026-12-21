module Decision
  module Providers
    # Local open-weight model through Ollama, with the JSON Schema passed as `format`.
    class Ollama < LlmBase
      def name = "ollama"

      def model_name
        model_override.presence || AiSettings.get("ollama_decision_model").presence || Llm.ollama_model
      end

      def available?
        return [ false, "Yerel LLM kapalı (LOCAL_LLM_ENABLED=1 ile açılır)" ] unless Llm.local_llm_enabled?

        if Llm::OllamaClient.reachable?(Llm.ollama_base_url, model: model_name)
          [ true, nil ]
        else
          [ false, "Ollama erişilemiyor ya da #{model_name} indirilmemiş" ]
        end
      end

      private

      def call_llm(system:, user:)
        Llm::OllamaClient.new(base_url: Llm.ollama_base_url, model: model_name)
                         .complete(system: system, user: user, schema: Schema::LLM_SCHEMA.deep_stringify_keys,
                                   schema_name: "ticket_decision", strict_schema: true, temperature: 0)
      end
    end
  end
end
