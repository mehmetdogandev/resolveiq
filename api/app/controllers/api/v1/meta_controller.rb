module Api
  module V1
    class MetaController < BaseController
      def show
        open_counts = Ticket.unresolved.group(:assignee_id).count
        render json: Catalog.as_json.merge(
          users: User.order(:role, :name).map { |u| u.summary_json.merge(open_tickets: open_counts[u.id].to_i) },
          customers: Customer.order(:name).limit(200).map(&:summary_json),
          macros: Macro.active.map(&:as_api_json),
          ai: {
            configured: Llm.configured?,
            mode: Llm.mode,
            model: case Llm.mode
                   when "openai" then Llm.model
                   when "ollama", "gemini" then Llm.free_model
                   end,
            local_llm_enabled: Llm.local_llm_enabled?,
            free_provider: Llm.free_provider,
            free_model: Llm.free_model,
            models: Llm::GeminiModels.as_json,
            local_model: Llm.ollama_model,
            paid_model: Llm.model,
            ollama_reachable: Llm.ollama_available?,
            openai_configured: ENV["OPENAI_API_KEY"].present?,
            gemini_configured: Llm.gemini_key.present?,
            decision_flow: AiSettings.decision_flow,
            decision_chain: AiSettings.decision_chain,
            product_label: AiSettings.product_label,
            classifier_trained: DecisionModel.current.present?
          },
          decision_schema: Decision::Schema.as_json,
          departments: Department.ordered.map(&:as_api_json)
        )
      end
    end
  end
end
