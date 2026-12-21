module Api
  module V1
    class AiController < BaseController
      rate_limit to: 30, within: 1.minute, by: -> { current_user&.id || request.remote_ip },
                 with: -> { render_error("Çok fazla AI isteği. Biraz sonra tekrar deneyin.", status: :too_many_requests, code: "rate_limited") }

      # Feature flag: "legacy" keeps the generative triage agent; "new" routes through
      # the decision layer (rules -> decision model -> human queue / KB-grounded draft).
      def triage
        ticket = Ticket.find(params[:id])
        flow = AiSettings.decision_flow
        return decide(ticket) if flow == "new"

        run = TriageAgent.call(ticket, user: current_user)
        send_result = TriageAutoSender.call(ticket: ticket, run: run, actor: current_user)
        audit!("ticket.triage_requested", ticket, {
          agent_run_id: run.id,
          source: run.source,
          auto_sent: send_result.sent,
          auto_sent_skip: send_result.skipped_reason
        })
        shadow = shadow_decision(ticket, run, send_result) if flow == "shadow"
        render json: {
          flow: flow,
          shadow_decision: shadow&.as_api_json,
          run: run.as_api_json,
          ticket: TicketPresenter.detail(ticket.reload, viewer: current_user),
          auto_sent: send_result.sent,
          auto_sent_skip: send_result.skipped_reason
        }, status: :created
      end

      def apply_triage
        ticket = Ticket.find(params[:id])
        run = AgentRun.find(params.require(:run_id))
        TriageApplier.call(ticket: ticket, run: run, actor: current_user,
                           fields: params.fetch(:fields, TriageApplier::FIELDS),
                           link_articles: params.fetch(:link_articles, true) != false)
        render json: { ticket: TicketPresenter.detail(ticket.reload, viewer: current_user) }
      end

      # Lets the bot work through open tickets nobody has decided on yet, a few per call.
      def answer_pending
        limit = params.fetch(:limit, 5).to_i.clamp(1, 10)
        result = Decision::AutoRunner.run_pending(actor: current_user, limit: limit)
        audit!("ai.answer_pending", nil, result.slice(:processed, :answered, :remaining))
        render json: result
      end

      def pattern_scan
        result = PatternDetector.call(user: current_user)
        render json: {
          groups_found: result[:groups_found],
          candidates_scanned: result[:candidates_scanned],
          proposals: result[:proposals].map { |p| { incident: p.incident.summary_json, run: p.run.as_api_json, created: p.created } }
        }
      end

      def prepare_incident_resolution
        incident = Incident.find(params[:id])
        raise ArgumentError, "Kapanmış bir olay için çözüm hazırlanamaz" if incident.resolved? || incident.dismissed?

        run = ResolutionAgent.for_incident(incident, user: current_user)
        render json: { run: run.as_api_json, incident: incident.reload.detail_json }, status: :created
      end

      def prepare_ticket_resolution
        ticket = Ticket.find(params[:id])
        run = ResolutionAgent.for_ticket(ticket, user: current_user)
        render json: { run: run.as_api_json }, status: :created
      end

      private

      # Shadow mode: the legacy flow has already answered; the decision layer only records
      # what it would have done. A failure here must never affect the legacy response.
      def shadow_decision(ticket, run, send_result)
        legacy = (run.output || {}).slice("priority", "category", "team").merge("auto_sent" => send_result.sent, "source" => run.source, "model" => run.model)
        Decision::Pipeline.call(ticket: ticket, user: current_user, shadow: true, legacy: legacy).decision
      rescue StandardError => e
        Rails.logger.warn("[shadow] decision failed: #{e.class}: #{e.message}")
        nil
      end

      def decide(ticket)
        # mode=draft (the "decide again" button): a verified answer goes to the reply box, not to the customer.
        outcome = Decision::Pipeline.call(ticket: ticket, user: current_user, deliver: params[:mode] != "draft")
        render json: {
          flow: "new",
          decision: outcome.decision.reload.as_api_json,
          run: outcome.draft_run&.as_api_json,
          ticket: TicketPresenter.detail(ticket.reload, viewer: current_user),
          auto_sent: outcome.auto_sent,
          auto_sent_skip: outcome.auto_sent_skip
        }, status: :created
      end
    end
  end
end
