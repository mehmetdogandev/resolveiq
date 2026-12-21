module Api
  module V1
    # Manager panel: which flow, which provider chain and which model actually run.
    # Keys stay in ENV; this endpoint only reports whether each one is present.
    class AiSettingsController < BaseController
      before_action :require_manager!

      def show
        render json: payload
      end

      def update
        attrs = params.require(:settings).permit(
          :decision_flow, :decision_strategy, :min_confidence, :bot_min_confidence, :escalate_low_confidence,
          :gemini_decision_model, :gemini_draft_model, :ollama_decision_model, :product_label,
          :auto_reply_enabled, :auto_reply_min_confidence, :auto_reply_max_per_ticket,
          decision_chain: [], draft_chain: []
        )
        AiSettings.update!(attrs, actor: current_user)
        audit!("ai.settings_updated", nil, changed: attrs.keys)
        render json: payload
      end

      # Live model lists: what the Gemini key can call and what Ollama has pulled.
      def models
        gemini = { configured: Llm.gemini_key.present?, models: [], error: nil }
        if gemini[:configured]
          begin
            gemini[:models] = Llm::GeminiClient.list_models(api_key: Llm.gemini_key, force: params[:refresh] == "1")
          rescue Llm::Error, Llm::Unavailable => e
            gemini[:error] = e.message
          end
        end
        render json: {
          gemini: gemini,
          ollama: { reachable: Llm.ollama_available?, base_url: Llm.ollama_base_url, models: ollama_models },
          openai: { configured: Llm.openai_key.present?, model: Llm.model }
        }
      end

      def retrain
        model = params[:kind] == "embedding" ? Decision::Classifier::EmbeddingTrainer.train! : Decision::Classifier::Trainer.train!
        audit!("ai.classifier_retrained", nil, model: model.name, trained_on: model.trained_on, feature_type: model.feature_type)
        render json: { model: model.summary_json }
      end

      private

      def payload
        {
          settings: AiSettings.all,
          options: { flows: AiSettings::FLOWS, strategies: AiSettings::STRATEGIES, decision_providers: AiSettings::DECISION_PROVIDERS, draft_providers: AiSettings::DRAFT_PROVIDERS },
          providers: Decision::Providers.status,
          classifier: DecisionModel.current&.summary_json,
          embedding: { identity: Decision::Embedder.identity, model: DecisionModel.current("embedding")&.summary_json },
          dataset: DecisionExample.group(:split, :source).count.map { |(split, source), count| { split: split, source: source, count: count } },
          keys: { gemini: Llm.gemini_key.present?, openai: Llm.openai_key.present? }
        }
      end

      def ollama_models
        return [] unless Llm.ollama_available?

        uri = URI("#{Llm.ollama_base_url.sub(%r{/\z}, '')}/api/tags")
        res = Net::HTTP.start(uri.host, uri.port, open_timeout: 2, read_timeout: 3) { |http| http.get(uri.path) }
        Array(JSON.parse(res.body)["models"]).map { |m| { id: m["name"], size_bytes: m["size"] } }
      rescue StandardError
        []
      end
    end
  end
end
