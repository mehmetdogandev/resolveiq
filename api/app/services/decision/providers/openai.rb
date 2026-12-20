module Decision
  module Providers
    # Paid option kept for comparison; not part of the default chain.
    class Openai < LlmBase
      def name = "openai"

      def available?
        Llm.openai_key.present? ? [ true, nil ] : [ false, "OPENAI_API_KEY tanımlı değil" ]
      end

      def model_name = model_override.presence || Llm.model

      private

      def call_llm(system:, user:)
        raise ProviderError, "OPENAI_API_KEY tanımlı değil" if Llm.openai_key.blank?

        Llm::OpenaiClient.new(api_key: Llm.openai_key, model: model_name)
                         .complete(system: system, user: user, schema: Schema::LLM_SCHEMA, schema_name: "ticket_decision")
      end
    end
  end
end
