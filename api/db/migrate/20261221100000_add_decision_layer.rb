# Decision layer: closed-option routing decisions made by a decision model,
# a human review queue, a labeled dataset and runtime AI settings.
# Fully reversible; the legacy triage flow does not depend on any of it.
class AddDecisionLayer < ActiveRecord::Migration[8.1]
  OLD_CHANNELS = %w[email web chat].freeze
  NEW_CHANNELS = %w[email web chat sms whatsapp].freeze
  OLD_SOURCES = %w[openai ollama repeatable fallback fake none].freeze
  NEW_SOURCES = %w[openai ollama gemini classifier repeatable fallback fake none].freeze

  def up
    create_table :departments do |t|
      t.string :code, null: false
      t.string :name, null: false
      t.text :description
      t.integer :sla_minutes, null: false, default: 240
      t.string :legacy_team
      t.integer :position, null: false, default: 0
      t.timestamps
    end
    add_index :departments, :code, unique: true

    create_table :ticket_decisions do |t|
      t.references :ticket, null: false, foreign_key: { on_delete: :cascade }
      t.string :flow, null: false, default: "new"
      t.string :status, null: false
      t.string :birim
      t.string :cevaplayan
      t.string :oncelik
      t.string :risk
      t.string :cevap_dokumanda_var_mi
      t.jsonb :confidences, null: false, default: {}
      t.jsonb :explanation, null: false, default: {}
      t.string :provider
      t.string :model
      t.integer :latency_ms
      t.integer :tokens_in, null: false, default: 0
      t.integer :tokens_out, null: false, default: 0
      t.decimal :cost_usd, precision: 12, scale: 8, null: false, default: 0
      t.jsonb :attempts, null: false, default: []
      t.jsonb :rule_hits, null: false, default: []
      t.jsonb :handoff_reasons, null: false, default: []
      t.boolean :handed_off, null: false, default: false
      t.jsonb :original_fields, null: false, default: {}
      t.bigint :requested_by_id
      t.bigint :reviewed_by_id
      t.datetime :reviewed_at
      t.bigint :draft_run_id
      t.timestamps
    end
    add_index :ticket_decisions, %i[status created_at]
    add_check_constraint :ticket_decisions, "status IN ('auto','pending_review','approved','corrected')", name: "ticket_decisions_status_check"
    add_foreign_key :ticket_decisions, :users, column: :requested_by_id, on_delete: :nullify
    add_foreign_key :ticket_decisions, :users, column: :reviewed_by_id, on_delete: :nullify
    add_foreign_key :ticket_decisions, :agent_runs, column: :draft_run_id, on_delete: :nullify

    create_table :decision_examples do |t|
      t.string :external_ref
      t.text :text, null: false
      t.string :channel
      t.string :product
      t.string :birim, null: false
      t.string :cevaplayan, null: false
      t.string :oncelik, null: false
      t.string :risk, null: false
      t.string :cevap_dokumanda_var_mi, null: false
      t.string :split, null: false, default: "train"
      t.string :source, null: false, default: "seed"
      t.string :note
      t.bigint :ticket_id
      t.timestamps
    end
    add_index :decision_examples, :external_ref, unique: true
    add_index :decision_examples, :split
    add_check_constraint :decision_examples, "split IN ('train','validation','test')", name: "decision_examples_split_check"
    add_check_constraint :decision_examples, "source IN ('seed','correction','approval')", name: "decision_examples_source_check"

    create_table :decision_models do |t|
      t.string :name, null: false
      t.string :feature_type, null: false, default: "tfidf"
      t.jsonb :payload, null: false, default: {}
      t.jsonb :metrics, null: false, default: {}
      t.integer :trained_on, null: false, default: 0
      t.boolean :active, null: false, default: false
      t.timestamps
    end
    add_index :decision_models, :active

    create_table :app_settings do |t|
      t.string :key, null: false
      t.jsonb :value, null: false, default: {}
      t.bigint :updated_by_id
      t.timestamps
    end
    add_index :app_settings, :key, unique: true

    add_column :users, :department, :string
    add_column :users, :skills, :string, array: true, null: false, default: []
    add_column :users, :languages, :string, array: true, null: false, default: [ "tr" ]
    add_column :customers, :preferred_channel, :string
    add_column :customers, :vip, :boolean, null: false, default: false

    swap_check(:tickets, "tickets_channel_check", "channel", NEW_CHANNELS)
    swap_check(:sla_policies, "sla_policies_channel_check", "channel", NEW_CHANNELS, nullable: true)
    swap_check(:agent_runs, "agent_runs_source_check", "source", NEW_SOURCES)
  end

  def down
    execute "UPDATE tickets SET channel = 'chat' WHERE channel IN ('sms','whatsapp')"
    execute "UPDATE sla_policies SET channel = NULL WHERE channel IN ('sms','whatsapp')"
    execute "UPDATE agent_runs SET source = 'none' WHERE source IN ('gemini','classifier')"
    swap_check(:tickets, "tickets_channel_check", "channel", OLD_CHANNELS)
    swap_check(:sla_policies, "sla_policies_channel_check", "channel", OLD_CHANNELS, nullable: true)
    swap_check(:agent_runs, "agent_runs_source_check", "source", OLD_SOURCES)

    remove_column :customers, :vip
    remove_column :customers, :preferred_channel
    remove_column :users, :languages
    remove_column :users, :skills
    remove_column :users, :department

    drop_table :app_settings
    drop_table :decision_models
    drop_table :decision_examples
    drop_table :ticket_decisions
    drop_table :departments
  end

  private

  def swap_check(table, name, column, values, nullable: false)
    remove_check_constraint table, name: name
    list = values.map { |v| "'#{v}'" }.join(", ")
    expr = "#{column} IN (#{list})"
    expr = "#{column} IS NULL OR #{expr}" if nullable
    add_check_constraint table, expr, name: name
  end
end
