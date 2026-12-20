module Decision
  module Providers
    # Google free tier via an AI Studio key, constrained to the enum schema.
    class Gemini < LlmBase
      def name = "gemini"

      def available?
        Llm.gemini_key.present? ? [ true, nil ] : [ false, "GEMINI_API_KEY tanımlı değil" ]
      end

      def model_name
        Llm.gemini_model(model_override.presence || AiSettings.get("gemini_decision_model"))
      end

      private

      def call_llm(system:, user:)
        raise ProviderError, "GEMINI_API_KEY tanımlı değil" if Llm.gemini_key.blank?

        Llm::GeminiClient.new(api_key: Llm.gemini_key, model: model_name)
                         .complete(system: system, user: user, schema: Schema::LLM_SCHEMA, schema_name: "ticket_decision", temperature: 0)
      end
    end
  end
end
