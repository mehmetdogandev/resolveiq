# P1 of the decision layer: shadow-mode decisions, cached embeddings for the
# embedding classifier, and customer companies. Fully reversible.
class AddDecisionP1 < ActiveRecord::Migration[8.1]
  OLD_STATUSES = %w[auto pending_review approved corrected].freeze
  NEW_STATUSES = (OLD_STATUSES + %w[shadow]).freeze

  def up
    create_table :companies do |t|
      t.string :code, null: false
      t.string :name, null: false
      t.string :sector
      t.string :city
      t.string :tier, null: false, default: "standard"
      t.timestamps
    end
    add_index :companies, :code, unique: true
    add_reference :customers, :company, foreign_key: { on_delete: :nullify }, null: true

    add_column :decision_examples, :embedding, :jsonb
    add_column :decision_examples, :embedding_model, :string

    swap_status(NEW_STATUSES)
  end

  def down
    execute "DELETE FROM ticket_decisions WHERE status = 'shadow'"
    swap_status(OLD_STATUSES)
    remove_column :decision_examples, :embedding_model
    remove_column :decision_examples, :embedding
    remove_reference :customers, :company, foreign_key: true
    drop_table :companies
  end

  private

  def swap_status(values)
    remove_check_constraint :ticket_decisions, name: "ticket_decisions_status_check"
    add_check_constraint :ticket_decisions, "status IN (#{values.map { |v| "'#{v}'" }.join(',')})", name: "ticket_decisions_status_check"
  end
end
