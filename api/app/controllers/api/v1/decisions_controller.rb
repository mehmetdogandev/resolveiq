module Api
  module V1
    # Human review queue for routing decisions.
    class DecisionsController < BaseController
      def index
        status = params[:status].presence || "pending_review"
        scope = TicketDecision.includes(:reviewed_by, :draft_run, ticket: :customer).recent
        scope = scope.where(status: status) unless status == "all"
        records, meta = paginate(scope)
        render json: {
          decisions: records.map { |d| d.as_api_json(include_ticket: true) },
          meta: meta,
          counts: TicketDecision.group(:status).count,
          shadow_summary: (shadow_summary if status == "shadow"),
          schema: Decision::Schema.as_json
        }
      end

      def approve
        decision = Decision::Review.approve!(TicketDecision.find(params[:id]), actor: current_user)
        render json: { decision: decision.as_api_json(include_ticket: true) }
      end

      def correct
        fields = params.require(:fields).permit(*Decision::Schema::FIELD_NAMES)
        decision = Decision::Review.correct!(TicketDecision.find(params[:id]), actor: current_user, fields: fields)
        render json: { decision: decision.as_api_json(include_ticket: true) }
      end

      private

      # Legacy flow vs. what the decision layer would have done, over recorded shadow decisions.
      def shadow_summary
        rows = TicketDecision.where(status: "shadow").recent.limit(1000).pluck(:explanation).map { |e| e["shadow"] || {} }
        compared = rows.reject { |r| r["priority_match"].nil? }
        {
          total: rows.size,
          would_handoff: rows.count { |r| r["would"] == "insan_onayi" },
          would_bot: rows.count { |r| r["would"] == "bot_yaniti" },
          would_assign: rows.count { |r| r["would"] == "birime_atama" },
          legacy_auto_sent: rows.count { |r| r.dig("legacy", "auto_sent") == true },
          legacy_sent_but_new_would_handoff: rows.count { |r| r["legacy_sent_but_new_would_handoff"] },
          priority_compared: compared.size,
          priority_match: compared.count { |r| r["priority_match"] }
        }
      end
    end
  end
end
