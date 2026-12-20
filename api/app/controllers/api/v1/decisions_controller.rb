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
    end
  end
end
