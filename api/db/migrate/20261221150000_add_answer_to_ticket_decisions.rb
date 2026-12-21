# What the document-grounded answer line did for a decision: passages used,
# coverage and verification verdicts, and why it was sent or handed to a human.
class AddAnswerToTicketDecisions < ActiveRecord::Migration[8.1]
  def change
    add_column :ticket_decisions, :answer, :jsonb, null: false, default: {}
    add_index :ticket_decisions, "(answer->>'outcome')", name: "index_ticket_decisions_on_answer_outcome"
  end
end
